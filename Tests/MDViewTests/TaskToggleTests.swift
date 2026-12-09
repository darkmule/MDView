import XCTest
@testable import MDView

final class TaskToggleTests: XCTestCase {
    private func tick(_ text: String, line: Int, checked: Bool = true) -> String? {
        let lines = text.components(separatedBy: "\n")
        guard line < lines.count else {
            return TaskToggle.apply(to: text, line: line, checked: checked, expectedLine: "")?.text
        }
        return TaskToggle.apply(to: text, line: line, checked: checked, expectedLine: lines[line])?.text
    }

    func testTicksEachMarkerStyle() {
        XCTAssertEqual(tick("- [ ] a", line: 0), "- [x] a")
        XCTAssertEqual(tick("* [ ] a", line: 0), "* [x] a")
        XCTAssertEqual(tick("+ [ ] a", line: 0), "+ [x] a")
        XCTAssertEqual(tick("1. [ ] a", line: 0), "1. [x] a")
        XCTAssertEqual(tick("12) [ ] a", line: 0), "12) [x] a")
    }

    func testUnticksLowerAndUpperX() {
        XCTAssertEqual(tick("- [x] a", line: 0, checked: false), "- [ ] a")
        XCTAssertEqual(tick("- [X] a", line: 0, checked: false), "- [ ] a")
    }

    func testNestedAndQuoted() {
        let text = "- [ ] a\n  - [ ] b\n    - [x] c\n> - [ ] d\n> > - [ ] e\n- - [ ] f"
        XCTAssertEqual(tick(text, line: 1), "- [ ] a\n  - [x] b\n    - [x] c\n> - [ ] d\n> > - [ ] e\n- - [ ] f")
        XCTAssertEqual(tick(text, line: 2, checked: false), "- [ ] a\n  - [ ] b\n    - [ ] c\n> - [ ] d\n> > - [ ] e\n- - [ ] f")
        XCTAssertEqual(tick(text, line: 4), "- [ ] a\n  - [ ] b\n    - [x] c\n> - [ ] d\n> > - [x] e\n- - [ ] f")
        XCTAssertEqual(tick(text, line: 5), "- [ ] a\n  - [ ] b\n    - [x] c\n> - [ ] d\n> > - [ ] e\n- - [x] f")
    }

    func testKeepsCRLFAndEverythingElse() {
        let text = "# T\r\n\r\n- [ ] one\r\n- [ ] two\r\n"
        XCTAssertEqual(tick(text, line: 3), "# T\r\n\r\n- [ ] one\r\n- [x] two\r\n")
        let edit = TaskToggle.apply(to: text, line: 2, checked: true, expectedLine: "- [ ] one\r")
        XCTAssertEqual(edit?.line, "- [x] one\r")
        XCTAssertEqual(edit?.range, NSRange(location: 10, length: 1))
    }

    func testFirstAndLastLines() {
        XCTAssertEqual(tick("- [ ] a\n- [ ] b", line: 1), "- [ ] a\n- [x] b")
        XCTAssertEqual(tick("- [ ] a\n- [ ] b\n", line: 0), "- [x] a\n- [ ] b\n")
    }

    func testNonASCIIBeforeTheLine() {
        let text = "Emoji 🎉 and café\n- [ ] ünïcode ✓"
        XCTAssertEqual(tick(text, line: 1), "Emoji 🎉 and café\n- [x] ünïcode ✓")
    }

    func testRefusesStaleOrWrongRequests() {
        // Already in the requested state.
        XCTAssertNil(tick("- [x] a", line: 0, checked: true))
        // Not a task line.
        XCTAssertNil(tick("plain [ ] text", line: 0))
        XCTAssertNil(tick("- [ ]", line: 0))
        // Line out of range.
        XCTAssertNil(tick("- [ ] a", line: 3))
        XCTAssertNil(TaskToggle.apply(to: "- [ ] a", line: -1, checked: true, expectedLine: "- [ ] a"))
        // The line changed since the page was rendered.
        XCTAssertNil(TaskToggle.apply(to: "- [ ] a\n- [ ] b", line: 0, checked: true, expectedLine: "- [ ] b"))
    }

    func testUndoExpectationRoundTrips() throws {
        let text = "- [ ] a\n- [ ] b"
        let edit = try XCTUnwrap(TaskToggle.apply(to: text, line: 1, checked: true, expectedLine: "- [ ] b"))
        let back = TaskToggle.apply(to: edit.text, line: 1, checked: false, expectedLine: edit.line)
        XCTAssertEqual(back?.text, text)
    }
}

final class DecodeTests: XCTestCase {
    func testEncodingsAreRemembered() {
        XCTAssertEqual(MarkdownDocument.decode(Data("- [ ] a".utf8)).encoding, .utf8(bom: false))
        XCTAssertEqual(MarkdownDocument.decode(Data([0xEF, 0xBB, 0xBF]) + Data("a".utf8)).encoding, .utf8(bom: true))
        XCTAssertEqual(MarkdownDocument.decode(Data([0xFF, 0xFE, 0x61, 0x00])).encoding, .utf16(.utf16LittleEndian))
        XCTAssertEqual(MarkdownDocument.decode(Data([0x63, 0x61, 0x66, 0xE9])).encoding, .windows1252)
        XCTAssertEqual(MarkdownDocument.decode(Data([0x63, 0x61, 0x66, 0xE9])).text, "café")
    }
}
