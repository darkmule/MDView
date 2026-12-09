import AppKit
import UniformTypeIdentifiers

/// Makes MDView the default app for Markdown files, using the Launch Services API
/// (macOS 12+). macOS asks the user to confirm the change.
enum DefaultApp {
    private static let extensions = ["md", "markdown", "mdown", "mkd", "mkdn"]

    /// The Markdown UTI MDView imports, plus whatever types the extensions resolve to on
    /// this Mac (another app may declare its own type for .md).
    static var contentTypes: [UTType] {
        var types: [UTType] = []
        if let markdown = UTType("net.daringfireball.markdown") { types.append(markdown) }
        for ext in extensions {
            if let type = UTType(filenameExtension: ext), !types.contains(type) { types.append(type) }
        }
        return types
    }

    static var isDefault: Bool {
        let me = Bundle.main.bundleURL.standardizedFileURL
        return contentTypes.allSatisfy {
            NSWorkspace.shared.urlForApplication(toOpen: $0)?.standardizedFileURL == me
        }
    }

    static func makeDefault() {
        let app = Bundle.main.bundleURL
        let group = DispatchGroup()
        let lock = NSLock()
        var errors: [Error] = []
        for type in contentTypes {
            group.enter()
            NSWorkspace.shared.setDefaultApplication(at: app, toOpen: type) { error in
                if let error {
                    lock.lock()
                    errors.append(error)
                    lock.unlock()
                }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            let alert = NSAlert()
            if let error = errors.first {
                // The user declining the system prompt also lands here.
                alert.messageText = "MDView couldn't be made the default Markdown app"
                alert.informativeText = error.localizedDescription
                alert.alertStyle = .warning
            } else {
                alert.messageText = "MDView is now the default app for Markdown files"
            }
            alert.runModal()
        }
    }
}
