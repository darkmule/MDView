import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MainMenu.build()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Bench.mark("didFinishLaunching")
        // Get a web view ready for the next window. Not earlier: creating one during launch
        // holds up the first window more than it saves (measured with scripts/bench.sh).
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { WebViewPool.prewarm() }
        // Launched from the Dock or Spotlight with no file: offer an Open panel.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            if NSDocumentController.shared.documents.isEmpty {
                NSDocumentController.shared.openDocument(nil)
            }
        }
    }

    // A viewer never creates new documents.
    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { NSDocumentController.shared.openDocument(nil) }
        return false
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    @objc func makeDefaultMarkdownApp(_ sender: Any?) { DefaultApp.makeDefault() }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(makeDefaultMarkdownApp(_:)) {
            let isDefault = DefaultApp.isDefault
            menuItem.state = isDefault ? .on : .off
            return !isDefault
        }
        return true
    }
}

/// Treats every file it is asked to open as a Markdown document, whatever UTI
/// Launch Services reports for it (MindNode and others declare their own).
final class MDDocumentController: NSDocumentController {
    override func documentClass(forType typeName: String) -> AnyClass? {
        MarkdownDocument.self
    }

    override func typeForContents(of url: URL) throws -> String {
        Bench.mark("openRequest", url.lastPathComponent)
        return (try? super.typeForContents(of: url)) ?? "net.daringfireball.markdown"
    }
}
