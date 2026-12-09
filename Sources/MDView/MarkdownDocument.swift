import AppKit

/// A Markdown document. It opens in the rendered, read-only view; Edit Source (Cmd-U)
/// switches to a plain-text editor. Saving is classic Cmd-S (no autosave). When the file
/// changes on disk it reloads, unless there are unsaved edits, which are never replaced.
@objc(MarkdownDocument)
final class MarkdownDocument: NSDocument {
    /// The current Markdown text, including unsaved edits made in the editor.
    private(set) var text = ""
    /// How the file was stored, so saving writes it back the same way.
    private var encoding = FileEncoding.utf8(bom: false)
    private var watcher: FileWatcher?
    /// A tick is waiting to be saved (see toggleTask).
    private var tickSavePending = false

    enum FileEncoding: Equatable {
        case utf8(bom: Bool)
        case utf16(String.Encoding)
        case windows1252
        /// Not valid in any encoding we know: opened with replacement characters, so saving would lose bytes.
        case lossy
    }

    override static var autosavesInPlace: Bool { false }

    override var fileURL: URL? {
        didSet {
            guard oldValue != fileURL else { return }
            DispatchQueue.main.async { [weak self] in self?.startWatching() }
        }
    }

    override func makeWindowControllers() {
        addWindowController(DocumentWindowController(document: self))
    }

    private var viewControllers: [MarkdownViewController] {
        windowControllers.compactMap { ($0 as? DocumentWindowController)?.viewController }
    }

    // MARK: - Reading and writing

    override func read(from data: Data, ofType typeName: String) throws {
        let decoded = Self.decode(data)
        text = decoded.text
        encoding = decoded.encoding
        Bench.mark("docRead", "\(data.count)")
    }

    override func data(ofType typeName: String) throws -> Data {
        switch encoding {
        case .utf16(let order):
            guard let body = text.data(using: order) else { throw CocoaError(.fileWriteInapplicableStringEncoding) }
            return Data(order == .utf16BigEndian ? [0xFE, 0xFF] : [0xFF, 0xFE]) + body
        case .windows1252:
            // Text typed in the editor that Windows-1252 can't hold makes the file UTF-8.
            if let data = text.data(using: .windowsCP1252, allowLossyConversion: false) { return data }
            return Data(text.utf8)
        case .utf8(let bom):
            return (bom ? Data([0xEF, 0xBB, 0xBF]) : Data()) + Data(text.utf8)
        case .lossy:
            return Data(text.utf8)
        }
    }

    // Launch Services may report another app's UTI for a .md file; whatever type the file
    // was opened as, save it back as that type with its own extension.
    override static func isNativeType(_ type: String) -> Bool { true }

    override func writableTypes(for saveOperation: NSDocument.SaveOperationType) -> [String] {
        var types = super.writableTypes(for: saveOperation)
        if let fileType, !types.contains(fileType) { types.insert(fileType, at: 0) }
        return types
    }

    override func fileNameExtension(forType typeName: String, saveOperation: NSDocument.SaveOperationType) -> String? {
        fileURL?.pathExtension ?? super.fileNameExtension(forType: typeName, saveOperation: saveOperation)
    }

    /// The editor reports every change here; the undo manager tracks the edited state.
    func editorTextDidChange(_ newText: String) {
        text = newText
    }

    // MARK: - Task checkboxes

    /// A task checkbox was clicked in the rendered page: set the task on `line` to `checked`.
    /// Returns false, changing nothing, if the line no longer reads `expectedLine`.
    /// With no other unsaved edits the file is saved straight away; with unsaved edits from
    /// the editor, the tick joins them and is saved with Cmd-S.
    @discardableResult
    func toggleTask(line: Int, checked: Bool, expectedLine: String) -> Bool {
        guard encoding != .lossy,
              let edit = TaskToggle.apply(to: text, line: line, checked: checked, expectedLine: expectedLine)
        else { return false }
        let saveNow = !isDocumentEdited || tickSavePending
        if saveNow, fileChangedOnDisk() {
            reloadFromDisk() // the line may have moved: show the new contents instead
            return false
        }
        text = edit.text
        undoManager?.registerUndo(withTarget: self) { document in
            document.toggleTask(line: line, checked: !checked, expectedLine: edit.line)
        }
        undoManager?.setActionName(checked ? "Tick Task" : "Untick Task")
        viewControllers.forEach { $0.documentTaskToggled(edit) }
        if saveNow {
            tickSavePending = true
            // Wait until the undo manager has closed this change and marked the document edited.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                guard let self, self.tickSavePending else { return }
                self.tickSavePending = false
                if self.isDocumentEdited { self.save(nil) }
            }
        }
        return true
    }

    /// True if another app has written the file since we last read or saved it.
    private func fileChangedOnDisk() -> Bool {
        guard let path = fileURL?.path, let known = fileModificationDate,
              let onDisk = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
        else { return false }
        return onDisk.timeIntervalSince(known) > 0.001
    }

    override func revert(toContentsOf url: URL, ofType typeName: String) throws {
        try super.revert(toContentsOf: url, ofType: typeName) // re-reads, clears undo and edited state
        undoManager?.removeAllActions()
        viewControllers.forEach { $0.documentTextReplaced() }
    }

    override func printOperation(withSettings printSettings: [NSPrintInfo.AttributeKey: Any]) throws -> NSPrintOperation {
        guard let controller = viewControllers.first else {
            throw CocoaError(.featureUnsupported)
        }
        let info = (printInfo.copy() as? NSPrintInfo) ?? NSPrintInfo.shared
        info.dictionary().addEntries(from: printSettings)
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        info.topMargin = 36; info.bottomMargin = 36
        info.leftMargin = 36; info.rightMargin = 36
        return controller.makePrintOperation(printInfo: info)
    }

    // MARK: - Changes on disk

    // NSFilePresenter: coordinated writes by other apps land here.
    override func presentedItemDidChange() {
        DispatchQueue.main.async { [weak self] in self?.reloadFromDisk() }
    }

    override func close() {
        watcher = nil
        super.close()
    }

    /// Re-read the file. With unsaved edits this does nothing: the edits stay, and NSDocument's
    /// standard "changed by another application" check handles it when you save.
    func reloadFromDisk(force: Bool = false) {
        guard !isDocumentEdited else { return }
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return }
        if let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate {
            fileModificationDate = date
        }
        Bench.mark("reloadDetected", "\(data.count)")
        let decoded = Self.decode(data)
        // Our own saves land here too; the text is identical, so nothing visibly changes.
        guard force || decoded.text != text else { return }
        text = decoded.text
        encoding = decoded.encoding
        undoManager?.removeAllActions() // undo must not step back into the old file contents
        viewControllers.forEach { $0.documentTextReplaced(force: force) }
    }

    private func startWatching() {
        watcher = nil
        guard let url = fileURL else { return }
        watcher = FileWatcher(url: url) { [weak self] in self?.reloadFromDisk() }
    }

    /// Returns the text and how the file was encoded. UTF-16 is detected by its byte-order mark.
    static func decode(_ data: Data) -> (text: String, encoding: FileEncoding) {
        var s: String
        var encoding: FileEncoding
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]),
           let decoded = String(data: data, encoding: .utf16) {
            s = decoded
            encoding = .utf16(data.starts(with: [0xFE, 0xFF]) ? .utf16BigEndian : .utf16LittleEndian)
        } else if let utf8 = String(data: data, encoding: .utf8) {
            s = utf8
            encoding = .utf8(bom: data.starts(with: [0xEF, 0xBB, 0xBF]))
        } else if let latin = String(data: data, encoding: .windowsCP1252) {
            s = latin
            encoding = .windows1252
        } else {
            // Last resort: lossy decode so the file still opens (invalid bytes become U+FFFD).
            // swiftlint:disable:next optional_data_string_conversion
            s = String(decoding: data, as: UTF8.self)
            encoding = .lossy
        }
        if s.hasPrefix("\u{FEFF}") { s.removeFirst() }
        return (s, encoding)
    }
}
