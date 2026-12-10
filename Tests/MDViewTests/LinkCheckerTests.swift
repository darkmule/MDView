import XCTest
@testable import MDView

final class LinkCheckerTests: XCTestCase {
    func testStatusCodes() {
        XCTAssertEqual(LinkChecker.classify(200), .ok)
        XCTAssertEqual(LinkChecker.classify(301), .ok)
        XCTAssertEqual(LinkChecker.classify(404), .broken)
        XCTAssertEqual(LinkChecker.classify(410), .broken)
        // Often just a server that dislikes automated requests.
        XCTAssertEqual(LinkChecker.classify(403), .unknown)
        XCTAssertEqual(LinkChecker.classify(429), .unknown)
        XCTAssertEqual(LinkChecker.classify(503), .unknown)
        XCTAssertEqual(LinkChecker.classify(0), .unknown)
    }

    func testNetworkErrors() {
        XCTAssertEqual(LinkChecker.classify(URLError(.cannotFindHost)), .broken)
        XCTAssertEqual(LinkChecker.classify(URLError(.notConnectedToInternet)), .unknown)
        XCTAssertEqual(LinkChecker.classify(URLError(.timedOut)), .unknown)
    }

    func testFileLinks() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let present = dir.appendingPathComponent("a b.md")
        try "x".write(to: present, atomically: true, encoding: .utf8)
        let missing = dir.appendingPathComponent("nope.md")

        let presentStatus = await LinkChecker.status(of: present.absoluteString + "#heading")
        let missingStatus = await LinkChecker.status(of: missing.absoluteString)
        XCTAssertEqual(presentStatus, .ok)
        XCTAssertEqual(missingStatus, .broken)
    }
}
