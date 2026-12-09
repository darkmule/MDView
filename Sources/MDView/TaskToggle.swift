import Foundation

/// The one edit a click on a task checkbox makes: flip the character between the brackets
/// of `- [ ]` / `- [x]` on one line. Lines are counted by "\n" only, the same way the page
/// counts them, so a "\r" simply stays part of its line.
enum TaskToggle {
    struct Edit {
        /// The whole text after the edit.
        let text: String
        /// The UTF-16 range of the character that changed.
        let range: NSRange
        /// The line as it reads after the edit (what undo expects to find).
        let line: String
    }

    // Blockquote prefixes, indentation and list markers, then "[", the state, "] ".
    // Must match TASK in Resources/tasks.js.
    private static let pattern = try? NSRegularExpression(
        pattern: #"^(?:[ \t]{0,3}>[ \t]?)*[ \t]*(?:(?:[-+*]|\d{1,9}[.)])[ \t]+)+\[([ xX])\] "#)

    /// Sets the task on `line` (0-based) to `checked`. Returns nil, changing nothing, unless
    /// that line still reads exactly `expectedLine` and is a task in the opposite state.
    static func apply(to text: String, line: Int, checked: Bool, expectedLine: String) -> Edit? {
        guard line >= 0, let pattern else { return nil }
        let ns = text as NSString
        guard let lineRange = range(ofLine: line, in: ns) else { return nil }
        let current = ns.substring(with: lineRange)
        guard current == expectedLine,
              let match = pattern.firstMatch(in: current, range: NSRange(location: 0, length: (current as NSString).length))
        else { return nil }
        let state = match.range(at: 1)
        let isChecked = (current as NSString).substring(with: state) != " "
        guard isChecked != checked else { return nil }
        let replacement = checked ? "x" : " "
        let range = NSRange(location: lineRange.location + state.location, length: 1)
        let newLine = (current as NSString).replacingCharacters(in: state, with: replacement)
        return Edit(text: ns.replacingCharacters(in: range, with: replacement), range: range, line: newLine)
    }

    /// The UTF-16 range of line `index`, without its "\n".
    static func range(ofLine index: Int, in text: NSString) -> NSRange? {
        var start = 0
        var current = 0
        while current < index {
            let newline = text.range(of: "\n", options: .literal,
                                     range: NSRange(location: start, length: text.length - start))
            if newline.location == NSNotFound { return nil }
            start = newline.location + 1
            current += 1
        }
        let newline = text.range(of: "\n", options: .literal,
                                 range: NSRange(location: start, length: text.length - start))
        let end = newline.location == NSNotFound ? text.length : newline.location
        return NSRange(location: start, length: end - start)
    }
}
