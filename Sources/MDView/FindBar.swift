import AppKit

/// A small Safari-style find bar shown above the page with Cmd+F.
final class FindBar: NSVisualEffectView, NSSearchFieldDelegate {
    let field = NSSearchField()
    private let status = NSTextField(labelWithString: "")

    /// (text, backwards, freshSearch)
    var onSearch: ((String, Bool, Bool) -> Void)?
    var onClose: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        material = .headerView
        blendingMode = .withinWindow
        state = .followsWindowActiveState

        field.placeholderString = "Find in page"
        field.sendsSearchStringImmediately = false
        field.delegate = self
        field.controlSize = .regular

        let prev = Self.button(symbol: "chevron.left", fallback: "<", tip: "Previous (Shift-Cmd-G)",
                               target: self, action: #selector(previous))
        let next = Self.button(symbol: "chevron.right", fallback: ">", tip: "Next (Cmd-G)",
                               target: self, action: #selector(nextMatch))
        let done = NSButton(title: "Done", target: self, action: #selector(close))
        done.bezelStyle = .rounded
        done.controlSize = .small

        status.textColor = .secondaryLabelColor
        status.font = .systemFont(ofSize: NSFont.smallSystemFontSize)

        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)

        let stack = NSStackView(views: [field, prev, next, status, spacer, done])
        stack.orientation = .horizontal
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let separator = NSBox()
        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false

        addSubview(stack)
        addSubview(separator)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: separator.topAnchor),
            separator.leadingAnchor.constraint(equalTo: leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: trailingAnchor),
            separator.bottomAnchor.constraint(equalTo: bottomAnchor),
            field.widthAnchor.constraint(greaterThanOrEqualToConstant: 180),
            field.widthAnchor.constraint(lessThanOrEqualToConstant: 320),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private static func button(symbol: String, fallback: String, tip: String,
                               target: AnyObject, action: Selector) -> NSButton {
        let button: NSButton
        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: tip) {
            button = NSButton(image: image, target: target, action: action)
        } else {
            button = NSButton(title: fallback, target: target, action: action)
        }
        button.bezelStyle = .rounded
        button.controlSize = .small
        button.toolTip = tip
        return button
    }

    func setStatus(_ text: String) { status.stringValue = text }

    @objc private func previous() { onSearch?(field.stringValue, true, false) }
    @objc private func nextMatch() { onSearch?(field.stringValue, false, false) }
    @objc private func close() { onClose?() }

    func controlTextDidChange(_ obj: Notification) {
        onSearch?(field.stringValue, false, true)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.insertNewline(_:)):
            let backwards = NSApp.currentEvent?.modifierFlags.contains(.shift) ?? false
            onSearch?(field.stringValue, backwards, false)
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            onClose?()
            return true
        default:
            return false
        }
    }
}
