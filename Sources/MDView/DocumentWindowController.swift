import AppKit

final class DocumentWindowController: NSWindowController, NSWindowDelegate, NSToolbarDelegate {
    let viewController: MarkdownViewController
    private static let frameKey = "MDViewWindowFrame"

    init(document: MarkdownDocument) {
        viewController = MarkdownViewController(document: document)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 980, height: 860),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: true)
        window.isReleasedWhenClosed = false
        window.contentViewController = viewController
        window.minSize = NSSize(width: 360, height: 240)
        window.tabbingIdentifier = "MDViewDocumentWindow"
        super.init(window: window)
        shouldCascadeWindows = false
        window.delegate = self
        installToolbar(in: window) // before place(): adding a toolbar later would change the frame
        place(window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Use the last saved frame; offset from the frontmost viewer window if one is open.
    private func place(_ window: NSWindow) {
        if let saved = UserDefaults.standard.string(forKey: Self.frameKey) {
            window.setFrame(from: saved)
        } else {
            window.center()
        }
        let others = NSApp.orderedWindows.filter {
            $0 !== window && $0.isVisible && $0.windowController is DocumentWindowController
        }
        if let front = others.first, !front.styleMask.contains(.fullScreen) {
            window.setFrameTopLeftPoint(NSPoint(x: front.frame.minX + 24, y: front.frame.maxY - 24))
            if let screen = window.screen ?? NSScreen.main {
                window.setFrame(window.constrainFrameRect(window.frame, to: screen), display: false)
            }
        }
    }

    private func saveFrame() {
        guard let window, !window.styleMask.contains(.fullScreen) else { return }
        UserDefaults.standard.set(window.frameDescriptor, forKey: Self.frameKey)
    }

    override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        Bench.mark("windowShown", window?.occlusionState.contains(.visible) == true ? "visible" : "occluded")
    }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        Bench.mark("occlusion", window?.occlusionState.contains(.visible) == true ? "visible" : "occluded")
    }

    func windowDidResize(_ notification: Notification) { saveFrame() }
    func windowDidMove(_ notification: Notification) { saveFrame() }
    func windowWillClose(_ notification: Notification) { saveFrame() }

    // MARK: - Toolbar

    private enum Item {
        static let zoom = NSToolbarItem.Identifier("MDView.zoom")
        static let source = NSToolbarItem.Identifier("MDView.source")
        static let reload = NSToolbarItem.Identifier("MDView.reload")
        static let reveal = NSToolbarItem.Identifier("MDView.reveal")
        static let print = NSToolbarItem.Identifier("MDView.print")
        static let find = NSToolbarItem.Identifier("MDView.find")
        static let links = NSToolbarItem.Identifier("MDView.links")
        static let nextBroken = NSToolbarItem.Identifier("MDView.nextBroken")
    }

    private func installToolbar(in window: NSWindow) {
        let toolbar = NSToolbar(identifier: "MDViewToolbar")
        toolbar.delegate = self
        toolbar.allowsUserCustomization = true
        toolbar.autosavesConfiguration = true
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar
        window.toolbarStyle = .unified
        window.titleVisibility = .visible

        // The Check Links button shows a filled icon while checking is on.
        viewController.onLinkCheckChange = { [weak toolbar] on in
            let item = toolbar?.items.first { $0.itemIdentifier == Item.links }
            item?.image = NSImage(systemSymbolName: on ? "link.circle.fill" : "link", accessibilityDescription: "Check Links")
        }

        // The Edit Source button is "selectable", so the toolbar draws it highlighted while editing.
        viewController.onSourceModeChange = { [weak toolbar] on in
            toolbar?.selectedItemIdentifier = on ? Item.source : nil
        }
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Item.zoom, Item.source, Item.reload, Item.reveal, Item.links, Item.nextBroken, .flexibleSpace, Item.print, Item.find]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar) + [.space]
    }

    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Item.source]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        switch id {
        case Item.zoom:
            return zoomItem()
        case Item.source:
            return button(id, "Edit Source", symbol: "chevron.left.forwardslash.chevron.right",
                          tip: "Edit the Markdown source (Cmd-U)",
                          action: #selector(MarkdownViewController.mdToggleSource(_:)))
        case Item.reload:
            return button(id, "Reload", symbol: "arrow.clockwise", tip: "Reload from disk (Cmd-R)",
                          action: #selector(MarkdownViewController.mdReload(_:)))
        case Item.reveal:
            return button(id, "Show in Finder", symbol: "folder", tip: "Show in Finder (Shift-Cmd-R)",
                          action: #selector(MarkdownViewController.mdRevealInFinder(_:)))
        case Item.links:
            return button(id, "Check Links", symbol: "link",
                          tip: "Mark working and broken links, with a count in the title bar (Shift-Cmd-L)",
                          action: #selector(MarkdownViewController.mdToggleLinkCheck(_:)))
        case Item.nextBroken:
            return button(id, "Next Broken Link", symbol: "exclamationmark.triangle",
                          tip: "Jump to the next broken link (Option-Cmd-L)",
                          action: #selector(MarkdownViewController.mdNextBrokenLink(_:)))
        case Item.print:
            return button(id, "Print", symbol: "printer", tip: "Print (Cmd-P)",
                          action: #selector(NSDocument.printDocument(_:)))
        case Item.find:
            return button(id, "Find", symbol: "magnifyingglass", tip: "Find in page (Cmd-F)",
                          action: #selector(MarkdownViewController.showFindBar(_:)))
        default:
            return nil
        }
    }

    /// A plain toolbar button. target nil sends the action up the responder chain
    /// (web view -> MarkdownViewController -> window -> this controller -> document).
    private func button(_ id: NSToolbarItem.Identifier, _ label: String, symbol: String,
                        tip: String, action: Selector) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: id)
        item.label = label
        item.paletteLabel = label
        item.toolTip = tip
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        item.isBordered = true
        item.target = nil
        item.action = action
        return item
    }

    /// Zoom out / actual size / zoom in as one grouped control. Each sub-item sends its own
    /// action up the responder chain, so no dispatching is needed here.
    private func zoomItem() -> NSToolbarItem {
        // (label, SF Symbol, tooltip, action)
        // swiftlint:disable:next large_tuple
        let parts: [(String, String, String, Selector)] = [
            ("Zoom Out", "minus.magnifyingglass", "Zoom Out (Cmd--)", #selector(MarkdownViewController.mdZoomOut(_:))),
            ("Actual Size", "1.magnifyingglass", "Actual Size (Cmd-0)", #selector(MarkdownViewController.mdActualSize(_:))),
            ("Zoom In", "plus.magnifyingglass", "Zoom In (Cmd-=)", #selector(MarkdownViewController.mdZoomIn(_:))),
        ]
        let group = NSToolbarItemGroup(itemIdentifier: Item.zoom)
        group.subitems = parts.map { label, symbol, tip, action in
            button(NSToolbarItem.Identifier("MDView.zoom.\(label)"), label, symbol: symbol, tip: tip, action: action)
        }
        group.controlRepresentation = .expanded
        group.selectionMode = .momentary
        group.label = "Zoom"
        group.paletteLabel = "Zoom"
        group.toolTip = "Zoom out, actual size, zoom in"
        return group
    }
}
