import AppKit

enum MainMenu {
    static func build() -> NSMenu {
        let main = NSMenu(title: "Main")
        let appName = "MDView"

        // App menu
        let appMenu = NSMenu(title: appName)
        appMenu.addItem(withTitle: "About \(appName)",
                        action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Make \(appName) the Default Markdown App",
                        action: #selector(AppDelegate.makeDefaultMarkdownApp(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        let services = NSMenu(title: "Services")
        appMenu.addItem(withTitle: "Services", action: nil, keyEquivalent: "").submenu = services
        NSApp.servicesMenu = services
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide \(appName)", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Hide Others",
                        action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
            .keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit \(appName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        add(appMenu, to: main)

        // File
        let file = NSMenu(title: "File")
        file.addItem(withTitle: "Open…", action: #selector(NSDocumentController.openDocument(_:)), keyEquivalent: "o")
        let recent = NSMenu(title: "Open Recent")
        recent.addItem(withTitle: "Clear Menu",
                       action: #selector(NSDocumentController.clearRecentDocuments(_:)), keyEquivalent: "")
        let recentSel = NSSelectorFromString("_setMenuName:")
        if recent.responds(to: recentSel) { recent.perform(recentSel, with: "NSRecentDocumentsMenu") }
        file.addItem(withTitle: "Open Recent", action: nil, keyEquivalent: "").submenu = recent
        file.addItem(.separator())
        file.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        file.addItem(withTitle: "Save", action: #selector(NSDocument.save(_:)), keyEquivalent: "s")
        file.addItem(withTitle: "Revert to Saved", action: #selector(NSDocument.revertToSaved(_:)), keyEquivalent: "")
        file.addItem(withTitle: "Show in Finder",
                     action: #selector(MarkdownViewController.mdRevealInFinder(_:)), keyEquivalent: "R")
            .keyEquivalentModifierMask = [.command, .shift]
        file.addItem(.separator())
        file.addItem(withTitle: "Page Setup…", action: #selector(NSDocument.runPageLayout(_:)), keyEquivalent: "P")
            .keyEquivalentModifierMask = [.command, .shift]
        file.addItem(withTitle: "Print…", action: #selector(NSDocument.printDocument(_:)), keyEquivalent: "p")
        add(file, to: main)

        // Edit
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
            .keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(.separator())
        let find = NSMenu(title: "Find")
        find.addItem(withTitle: "Find…", action: #selector(MarkdownViewController.showFindBar(_:)), keyEquivalent: "f")
        find.addItem(withTitle: "Find Next", action: #selector(MarkdownViewController.findNextMatch(_:)), keyEquivalent: "g")
        find.addItem(withTitle: "Find Previous",
                     action: #selector(MarkdownViewController.findPreviousMatch(_:)), keyEquivalent: "G")
            .keyEquivalentModifierMask = [.command, .shift]
        find.addItem(withTitle: "Use Selection for Find",
                     action: #selector(MarkdownViewController.useSelectionForFind(_:)), keyEquivalent: "e")
        edit.addItem(withTitle: "Find", action: nil, keyEquivalent: "").submenu = find
        add(edit, to: main)

        add(viewMenu(), to: main)

        // Window
        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        window.addItem(.separator())
        window.addItem(withTitle: "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        add(window, to: main)
        NSApp.windowsMenu = window

        return main
    }

    private static func viewMenu() -> NSMenu {
        let view = NSMenu(title: "View")
        view.addItem(withTitle: "Actual Size", action: #selector(MarkdownViewController.mdActualSize(_:)), keyEquivalent: "0")
        view.addItem(withTitle: "Zoom In", action: #selector(MarkdownViewController.mdZoomIn(_:)), keyEquivalent: "=")
        let zoomInPlus = view.addItem(withTitle: "Zoom In", action: #selector(MarkdownViewController.mdZoomIn(_:)), keyEquivalent: "+")
        zoomInPlus.isHidden = true
        zoomInPlus.allowsKeyEquivalentWhenHidden = true
        view.addItem(withTitle: "Zoom Out", action: #selector(MarkdownViewController.mdZoomOut(_:)), keyEquivalent: "-")
        view.addItem(.separator())
        view.addItem(withTitle: "Edit Source", action: #selector(MarkdownViewController.mdToggleSource(_:)), keyEquivalent: "u")
        view.addItem(withTitle: "Reload", action: #selector(MarkdownViewController.mdReload(_:)), keyEquivalent: "r")
        view.addItem(.separator())
        view.addItem(withTitle: "Check Links", action: #selector(MarkdownViewController.mdToggleLinkCheck(_:)), keyEquivalent: "L")
            .keyEquivalentModifierMask = [.command, .shift]
        view.addItem(withTitle: "Next Broken Link",
                     action: #selector(MarkdownViewController.mdNextBrokenLink(_:)), keyEquivalent: "l")
            .keyEquivalentModifierMask = [.command, .option]
        view.addItem(withTitle: "Previous Broken Link",
                     action: #selector(MarkdownViewController.mdPreviousBrokenLink(_:)), keyEquivalent: "L")
            .keyEquivalentModifierMask = [.command, .option, .shift]
        return view
    }

    private static func add(_ menu: NSMenu, to main: NSMenu) {
        let item = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
        item.submenu = menu
        main.addItem(item)
    }
}
