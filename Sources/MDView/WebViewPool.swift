import AppKit
import WebKit

/// Keeps one web view with viewer.html already loaded, so a new window can render at once
/// instead of waiting for a web content process to start and the template to load.
/// The first spare is started at launch, while the document is still being read; after a
/// window takes it, the next one is made once that window has had time to render.
enum WebViewPool {
    static let templateURL = Bundle.main.url(forResource: "viewer", withExtension: "html")
    /// One data store for all windows (nothing is stored: it is in-memory only).
    private static let dataStore = WKWebsiteDataStore.nonPersistent()

    private final class Loader: NSObject, WKNavigationDelegate {
        var loaded = false
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            loaded = true
            Bench.mark("spareLoaded")
        }
    }

    private static var spare: (view: WKWebView, loader: Loader)?
    private static var refillScheduled = false

    static func makeWebView() -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = dataStore
        if Bench.enabled { config.userContentController.add(BenchMessages(), name: "bench") }
        config.userContentController.add(TaskMessages.shared, name: "task")
        let web = DocumentWebView(frame: NSRect(x: 0, y: 0, width: 980, height: 860), configuration: config)
        web.allowsMagnification = true
        web.allowsBackForwardNavigationGestures = false
        if #available(macOS 13.3, *) { web.isInspectable = true }
        return web
    }

    static func loadTemplate(into web: WKWebView) {
        if let templateURL {
            // Read access to the whole disk so relative (and ../) images and links resolve
            // against the document's own folder. Scripts in documents are blocked by the
            // page's Content-Security-Policy, and nothing is fetched from the network.
            web.loadFileURL(templateURL, allowingReadAccessTo: URL(fileURLWithPath: "/", isDirectory: true))
        } else {
            web.loadHTMLString("<p style='font:14px -apple-system'>viewer.html is missing from the app bundle.</p>",
                               baseURL: nil)
        }
    }

    /// Start loading a spare web view if there isn't one.
    static func prewarm() {
        guard spare == nil, !Bench.off.contains("pool") else { return }
        let web = makeWebView()
        let loader = Loader()
        web.navigationDelegate = loader
        loadTemplate(into: web)
        spare = (web, loader)
        Bench.mark("spareStarted")
    }

    /// A web view for a new window. `loaded` says whether viewer.html has finished loading;
    /// if not, the caller becomes the navigation delegate and gets didFinish as usual.
    static func take() -> (view: WKWebView, loaded: Bool) {
        defer { scheduleRefill() }
        if let (web, loader) = spare {
            spare = nil
            return (web, loader.loaded)
        }
        let web = makeWebView()
        loadTemplate(into: web)
        return (web, false)
    }

    private static func scheduleRefill() {
        guard !refillScheduled else { return }
        refillScheduled = true
        // Late enough not to compete with the window that was just opened.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            refillScheduled = false
            prewarm()
        }
    }
}

/// Receives "painted" messages from viewer.js when benchmarking (see Bench.swift).
final class BenchMessages: NSObject, WKScriptMessageHandler {
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        Bench.mark("painted", "\(message.body)")
    }
}

/// Receives task checkbox clicks from viewer.js and hands them to the window's view controller.
/// One shared handler: it finds the controller through the web view, so it holds nothing.
final class TaskMessages: NSObject, WKScriptMessageHandler {
    static let shared = TaskMessages()

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame,
              let body = message.body as? [String: Any],
              let line = body["line"] as? Int,
              let checked = body["checked"] as? Bool,
              let text = body["text"] as? String,
              let target = message.webView?.navigationDelegate as? MarkdownViewController
        else { return }
        target.taskClicked(line: line, checked: checked, lineText: text)
    }
}

/// The page itself has nothing to undo, so Undo and Redo go to the document: that is where
/// a ticked checkbox registers its undo.
final class DocumentWebView: WKWebView {
    var documentUndoManager: () -> UndoManager? = { nil }

    @objc func undo(_ sender: Any?) { documentUndoManager()?.undo() }
    @objc func redo(_ sender: Any?) { documentUndoManager()?.redo() }

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        let manager = documentUndoManager()
        if item.action == #selector(undo(_:)) {
            (item as? NSMenuItem)?.title = manager?.undoMenuItemTitle ?? "Undo"
            return manager?.canUndo ?? false
        }
        if item.action == #selector(redo(_:)) {
            (item as? NSMenuItem)?.title = manager?.redoMenuItemTitle ?? "Redo"
            return manager?.canRedo ?? false
        }
        return super.validateUserInterfaceItem(item)
    }
}
