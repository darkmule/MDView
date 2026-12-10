import AppKit
import WebKit

/// Hosts the WKWebView that renders the document with the bundled viewer.html, the
/// plain-text source editor that Edit Source swaps in, and the find bar.
/// Menu actions for zoom, find, editing and reload land here.
final class MarkdownViewController: NSViewController, WKNavigationDelegate, WKUIDelegate,
                                    NSTextViewDelegate, NSMenuItemValidation, NSToolbarItemValidation {
    private weak var document: MarkdownDocument?
    var webView: WKWebView!
    private var editorScroll: NSScrollView!
    private var textView: NSTextView!
    private let findBar = FindBar(frame: .zero)
    private var contentTopToFindBar: NSLayoutConstraint!
    private var contentTopToView: NSLayoutConstraint!
    var pageLoaded = false
    /// Set once a render has run in the page. If it hasn't shortly after the window
    /// appears, or the page fails to load, a message replaces the blank page.
    var hasRendered = false
    let problemLabel = NSTextField(wrappingLabelWithString: "")
    /// The text the web view last rendered, so returning from the editor only re-renders if needed.
    private var renderedText: String?
    private(set) var isEditingSource = false
    /// Called when the window switches between rendered view and editor (toolbar highlights its button).
    var onSourceModeChange: ((Bool) -> Void)?
    /// Check Links is on: links in the page carry ok/broken marks and the window subtitle has the count.
    var linkCheckOn = false
    /// Called when Check Links is switched on or off (the toolbar button changes its icon).
    var onLinkCheckChange: ((Bool) -> Void)?
    var linkCheckTask: Task<Void, Never>?
    var brokenLinkCount = 0
    /// Web answers kept while Check Links stays on, so a reload doesn't ask every server again.
    /// Reload (Cmd-R) clears it. File links are cheap, so they are always checked afresh.
    var webLinkCache: [String: LinkChecker.Status] = [:]
    private static let editorColumnWidth: CGFloat = 900
    private let templateURL = WebViewPool.templateURL

    private static let zoomKey = "MDViewPageZoom"
    private static let zoomSteps: [CGFloat] = [0.5, 0.67, 0.75, 0.8, 0.9, 1.0, 1.1, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0]
    static let markdownExtensions: Set<String> = ["md", "markdown", "mdown", "mkd", "mkdn", "mdwn", "mdtxt", "mdtext"]

    init(document: MarkdownDocument) {
        self.document = document
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    // MARK: - View

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 980, height: 860))

        // Usually a pre-warmed web view whose viewer.html is already loaded (see WebViewPool).
        let (web, loaded) = WebViewPool.take()
        pageLoaded = loaded
        web.navigationDelegate = self
        web.uiDelegate = self
        (web as? DocumentWebView)?.documentUndoManager = { [weak self] in self?.document?.undoManager }
        web.frame = root.bounds
        web.translatesAutoresizingMaskIntoConstraints = false

        findBar.translatesAutoresizingMaskIntoConstraints = false
        findBar.isHidden = true
        findBar.onSearch = { [weak self] text, backwards, fresh in
            self?.find(text, backwards: backwards, fresh: fresh)
        }
        findBar.onClose = { [weak self] in self?.hideFindBar() }

        // The editor: plain text only, monospaced, no smart substitutions, system colours for dark mode.
        let scroll = NSTextView.scrollableTextView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.isHidden = true
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = true
        scroll.backgroundColor = .textBackgroundColor
        // scrollableTextView() always returns an NSTextView as its document view.
        // swiftlint:disable:next force_cast
        let text = scroll.documentView as! NSTextView
        text.delegate = self
        text.isRichText = false
        text.importsGraphics = false
        text.usesFontPanel = false
        text.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        text.textColor = .textColor
        text.backgroundColor = .textBackgroundColor
        text.drawsBackground = true
        text.insertionPointColor = .textColor
        text.allowsUndo = true
        text.isAutomaticQuoteSubstitutionEnabled = false
        text.isAutomaticDashSubstitutionEnabled = false
        text.isAutomaticTextReplacementEnabled = false
        text.isAutomaticSpellingCorrectionEnabled = false
        text.isContinuousSpellCheckingEnabled = false
        text.isGrammarCheckingEnabled = false
        text.isAutomaticLinkDetectionEnabled = false
        text.isAutomaticDataDetectionEnabled = false
        text.isAutomaticTextCompletionEnabled = false
        text.smartInsertDeleteEnabled = false
        text.usesFindBar = true
        text.isIncrementalSearchingEnabled = true
        text.textContainerInset = NSSize(width: 24, height: 24)

        // Web view and editor share one slot under the find bar; only one is visible at a time.
        root.addSubview(findBar)
        root.addSubview(web)
        root.addSubview(scroll)
        contentTopToFindBar = web.topAnchor.constraint(equalTo: findBar.bottomAnchor)
        contentTopToView = web.topAnchor.constraint(equalTo: root.topAnchor)
        NSLayoutConstraint.activate([
            findBar.topAnchor.constraint(equalTo: root.topAnchor),
            findBar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            findBar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            web.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            web.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            contentTopToView,
            scroll.topAnchor.constraint(equalTo: web.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])

        // Shown over the page only when it can't display the document (see showProblem).
        problemLabel.translatesAutoresizingMaskIntoConstraints = false
        problemLabel.alignment = .center
        problemLabel.textColor = .secondaryLabelColor
        problemLabel.isHidden = true
        root.addSubview(problemLabel)
        NSLayoutConstraint.activate([
            problemLabel.centerXAnchor.constraint(equalTo: web.centerXAnchor),
            problemLabel.centerYAnchor.constraint(equalTo: web.centerYAnchor),
            problemLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 520),
            problemLabel.leadingAnchor.constraint(greaterThanOrEqualTo: root.leadingAnchor, constant: 32),
        ])

        webView = web
        editorScroll = scroll
        textView = text
        view = root
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        // Cap the text column near 900pt and centre it, like the rendered page.
        let width = editorScroll.contentSize.width
        let side = max(24, ((width - Self.editorColumnWidth) / 2).rounded())
        if textView.textContainerInset.width != side {
            textView.textContainerInset = NSSize(width: side, height: 24)
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let savedZoom = UserDefaults.standard.double(forKey: Self.zoomKey)
        if savedZoom > 0 { webView.pageZoom = CGFloat(savedZoom) }

        // A pre-warmed page is ready now: render before the window is even on screen.
        // Otherwise the first render happens in didFinish.
        if pageLoaded { render() }
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(webView)
        // Never leave a silent blank window: if nothing has rendered after a few seconds
        // (for example macOS is waiting on, or was refused, folder access), say so.
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard let self, !self.hasRendered else { return }
            self.showProblem(nil)
        }
    }

    // MARK: - Rendering

    /// force: rebuild the whole page (Cmd-R); otherwise only changed blocks are replaced.
    func render(force: Bool = false) {
        guard pageLoaded, let document else { return }
        if force { webLinkCache.removeAll() }
        renderedText = document.text
        let base = document.fileURL?.deletingLastPathComponent().absoluteString ?? ""
        let args: [Any] = [document.text, base, force, Array(Bench.off)]
        guard let json = try? JSONSerialization.data(withJSONObject: args),
              let args = String(data: json, encoding: .utf8) else { return }
        Bench.mark("renderStart", "\(document.text.utf8.count)")
        webView.evaluateJavaScript("window.MDView.render.apply(null, \(args)); true") { [weak self] _, error in
            if let error {
                NSLog("MDView: render failed: \(error)")
                self?.showProblem(error)
            } else {
                self?.hasRendered = true
                self?.hideProblem()
                if self?.linkCheckOn == true { self?.startLinkCheck() } // the page was rebuilt: marks are gone
            }
            Bench.mark("renderDone")
        }
    }

    /// The document's text was replaced from disk (or reverted): refresh both views.
    func documentTextReplaced(force: Bool = false) {
        render(force: force)
        guard let document, textView.string != document.text else { return }
        let selection = textView.selectedRange()
        let origin = editorScroll.contentView.bounds.origin
        textView.string = document.text
        let length = (textView.string as NSString).length
        textView.setSelectedRange(NSRange(location: min(selection.location, length), length: 0))
        editorScroll.contentView.scroll(to: origin)
        editorScroll.reflectScrolledClipView(editorScroll.contentView)
    }

    // MARK: - Task checkboxes

    /// A checkbox was clicked in the page. If the document refuses (the file changed under
    /// the page), rebuild the page from the text so the box shows its real state again.
    func taskClicked(line: Int, checked: Bool, lineText: String) {
        guard let document, !isEditingSource else { return }
        if !document.toggleTask(line: line, checked: checked, expectedLine: lineText) {
            NSSound.beep()
            render(force: true)
        }
    }

    /// The document flipped one task character (a click, or its undo): update both views.
    func documentTaskToggled(_ edit: TaskToggle.Edit) {
        render()
        // Keep the editor's text, cursor and scroll position: change just that character,
        // without registering it as typing (the document already registered the undo).
        guard let document, !textView.string.isEmpty else { return }
        let editor = textView.string as NSString
        if editor.length == (document.text as NSString).length, NSMaxRange(edit.range) <= editor.length {
            textView.textStorage?.replaceCharacters(in: edit.range, with: (document.text as NSString).substring(with: edit.range))
        }
        if textView.string != document.text { textView.string = document.text }
    }

    // MARK: - Editor

    func textDidChange(_ notification: Notification) {
        document?.editorTextDidChange(textView.string)
    }

    // Typing registers on the document's undo manager, so undo marks the document edited or clean.
    func undoManager(for view: NSTextView) -> UndoManager? {
        document?.undoManager
    }

    private func textFinder(_ action: NSTextFinder.Action) {
        let item = NSMenuItem()
        item.tag = action.rawValue
        textView.performTextFinderAction(item)
    }

    func makePrintOperation(printInfo: NSPrintInfo) -> NSPrintOperation {
        if isEditingSource {
            let op = NSPrintOperation(view: textView, printInfo: printInfo)
            op.showsPrintPanel = true
            op.showsProgressPanel = true
            op.jobTitle = document?.displayName
            return op
        }
        let op = webView.printOperation(with: printInfo)
        op.view?.frame = webView.bounds
        op.showsPrintPanel = true
        op.showsProgressPanel = true
        op.jobTitle = document?.displayName
        return op
    }

    // MARK: - Navigation and links

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        Bench.mark("webCommitted")
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Bench.mark("templateLoaded")
        pageLoaded = true
        render()
    }

    func webView(_ webView: WKWebView,
                 decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { decisionHandler(.cancel); return }
        let isMainFrame = action.targetFrame?.isMainFrame ?? false
        if action.navigationType == .other || action.navigationType == .reload,
           isMainFrame, isTemplate(url) || url.scheme == "about" {
            decisionHandler(.allow)
            return
        }
        decisionHandler(.cancel)
        switch action.navigationType {
        case .linkActivated:
            openLink(url)
        case .other where url.isFileURL && isMarkdown(url):
            openMarkdown(url) // e.g. a .md file dropped onto the window
        default:
            break
        }
    }

    // target="_blank" links
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url { openLink(url) }
        return nil
    }

    private func isTemplate(_ url: URL) -> Bool {
        guard url.isFileURL, let templateURL else { return false }
        return url.standardizedFileURL.path == templateURL.standardizedFileURL.path
    }

    private func isMarkdown(_ url: URL) -> Bool {
        Self.markdownExtensions.contains(url.pathExtension.lowercased())
    }

    private func openLink(_ url: URL) {
        guard url.isFileURL else {
            let blocked: Set<String> = ["javascript", "data", "about", "blob"]
            if let scheme = url.scheme?.lowercased(), !blocked.contains(scheme) {
                NSWorkspace.shared.open(url) // http(s) goes to the default browser
            }
            return
        }
        let file = URL(fileURLWithPath: url.path) // drop any #fragment or ?query
        if isMarkdown(file) {
            openMarkdown(file)
            return
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: file.path, isDirectory: &isDirectory) else {
            NSSound.beep()
            return
        }
        if isDirectory.boolValue || file.pathExtension.lowercased() == "app"
            || FileManager.default.isExecutableFile(atPath: file.path) {
            // Never launch apps or scripts from a document link; show them in Finder instead.
            NSWorkspace.shared.activateFileViewerSelecting([file])
        } else {
            NSWorkspace.shared.open(file)
        }
    }

    private func openMarkdown(_ url: URL) {
        NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
            if let error { NSApp.presentError(error) }
        }
    }

    // MARK: - Menu actions

    @objc func mdZoomIn(_ sender: Any?) { stepZoom(up: true) }
    @objc func mdZoomOut(_ sender: Any?) { stepZoom(up: false) }
    @objc func mdActualSize(_ sender: Any?) { setZoom(1.0) }

    private func stepZoom(up: Bool) {
        let current = webView.pageZoom
        let next = up ? Self.zoomSteps.first { $0 > current + 0.001 }
                      : Self.zoomSteps.last { $0 < current - 0.001 }
        if let next { setZoom(next) } else { NSSound.beep() }
    }

    private func setZoom(_ zoom: CGFloat) {
        webView.pageZoom = zoom
        UserDefaults.standard.set(Double(zoom), forKey: Self.zoomKey)
    }

    /// Edit Source (Cmd-U): swap between the rendered page and the plain-text editor.
    /// Each view keeps its own scroll position because it is only hidden, never rebuilt.
    @objc func mdToggleSource(_ sender: Any?) {
        guard let document else { return }
        Bench.mark("toggleStart", isEditingSource ? "toRendered" : "toEditor")
        defer {
            if Bench.enabled {
                view.window?.displayIfNeeded()
                DispatchQueue.main.async { Bench.mark("toggleShown") }
            }
        }
        isEditingSource.toggle()
        if isEditingSource {
            hideFindBar()
            if textView.string != document.text { textView.string = document.text }
            webView.isHidden = true
            problemLabel.isHidden = true
            editorScroll.isHidden = false
            view.window?.makeFirstResponder(textView)
        } else {
            textFinder(.hideFindInterface)
            if renderedText != document.text { render() } // shows unsaved edits too
            editorScroll.isHidden = true
            webView.isHidden = false
            problemLabel.isHidden = hasRendered || problemLabel.stringValue.isEmpty
            view.window?.makeFirstResponder(webView)
        }
        onSourceModeChange?(isEditingSource)
    }

    @objc func mdReload(_ sender: Any?) {
        guard let document else { return }
        if document.isDocumentEdited {
            document.revertToSaved(sender) // asks before discarding unsaved edits
        } else {
            document.reloadFromDisk(force: true)
        }
    }

    @objc func mdRevealInFinder(_ sender: Any?) {
        if let url = document?.fileURL { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }

    @objc func showFindBar(_ sender: Any?) {
        if isEditingSource { textFinder(.showFindInterface); return }
        if findBar.isHidden {
            findBar.isHidden = false
            contentTopToView.isActive = false
            contentTopToFindBar.isActive = true
        }
        view.window?.makeFirstResponder(findBar.field)
        findBar.field.selectText(nil)
    }

    private func hideFindBar() {
        guard !findBar.isHidden else { return }
        contentTopToFindBar.isActive = false
        contentTopToView.isActive = true
        findBar.isHidden = true
        findBar.setStatus("")
        if !isEditingSource { view.window?.makeFirstResponder(webView) }
    }

    @objc func findNextMatch(_ sender: Any?) {
        if isEditingSource { textFinder(.nextMatch); return }
        if findBar.field.stringValue.isEmpty { showFindBar(nil) } else { find(findBar.field.stringValue, backwards: false, fresh: false) }
    }

    @objc func findPreviousMatch(_ sender: Any?) {
        if isEditingSource { textFinder(.previousMatch); return }
        if findBar.field.stringValue.isEmpty { showFindBar(nil) } else { find(findBar.field.stringValue, backwards: true, fresh: false) }
    }

    @objc func useSelectionForFind(_ sender: Any?) {
        if isEditingSource { textFinder(.setSearchString); return }
        webView.evaluateJavaScript("window.MDView.selectionText()") { [weak self] result, _ in
            guard let self, let text = result as? String, !text.isEmpty else { return }
            self.findBar.field.stringValue = text
            self.showFindBar(nil)
            self.find(text, backwards: false, fresh: true)
        }
    }

    private func find(_ text: String, backwards: Bool, fresh: Bool) {
        guard !text.isEmpty else { findBar.setStatus(""); return }
        let run = { [weak self] in
            guard let self else { return }
            let config = WKFindConfiguration()
            config.backwards = backwards
            config.caseSensitive = false
            config.wraps = true
            self.webView.find(text, configuration: config) { [weak self] result in
                self?.findBar.setStatus(result.matchFound ? "" : "Not found")
            }
        }
        if fresh {
            // Start a new search from the top instead of after the previous match.
            webView.evaluateJavaScript("window.getSelection().removeAllRanges(); true") { _, _ in run() }
        } else {
            run()
        }
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(mdToggleSource(_:)) {
            menuItem.state = isEditingSource ? .on : .off
        }
        if menuItem.action == #selector(mdToggleLinkCheck(_:)) {
            menuItem.state = linkCheckOn ? .on : .off
        }
        return validate(menuItem.action)
    }

    func validateToolbarItem(_ item: NSToolbarItem) -> Bool {
        validate(item.action)
    }

    /// Zoom applies to the rendered page, so it is unavailable while editing.
    private func validate(_ action: Selector?) -> Bool {
        let zoomActions = [#selector(mdZoomIn(_:)), #selector(mdZoomOut(_:)), #selector(mdActualSize(_:))]
        if let action, zoomActions.contains(action) { return !isEditingSource }
        if action == #selector(mdToggleLinkCheck(_:)) { return !isEditingSource }
        if action == #selector(mdNextBrokenLink(_:)) || action == #selector(mdPreviousBrokenLink(_:)) {
            return linkCheckOn && brokenLinkCount > 0 && !isEditingSource
        }
        return true
    }
}

// MARK: - When the page can't be shown

extension MarkdownViewController {
    /// Explains why the page is blank. Edit Source still works, since the text was read.
    func showProblem(_ error: Error?) {
        var text = "MDView couldn't display this document.\n\n"
            + "If macOS asked whether MDView may access files in this folder, choose Allow, "
            + "then press \u{2318}R to reload. You can change this later in System Settings > "
            + "Privacy & Security > Files & Folders.\n\nEdit Source (\u{2318}U) still shows the text."
        if let error { text += "\n\n(\(error.localizedDescription))" }
        problemLabel.stringValue = text
        problemLabel.isHidden = isEditingSource
    }

    func hideProblem() {
        problemLabel.isHidden = true
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        NSLog("MDView: page load failed: \(error)")
        showProblem(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        NSLog("MDView: page load failed: \(error)")
        showProblem(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // The page's process crashed or was killed: load the template again and re-render.
        NSLog("MDView: web content process terminated, reloading")
        pageLoaded = false
        hasRendered = false
        WebViewPool.loadTemplate(into: webView)
    }
}
