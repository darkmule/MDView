import Foundation

/// Decides whether a link in a document works: a file link by looking for the file, a web
/// link by asking the server for just the headers. Used by the Check Links toolbar button.
enum LinkChecker {
    enum Status: String {
        case ok
        case broken
        /// Couldn't tell: offline, timed out, or a server that refuses automated requests.
        case unknown
    }

    private static let maxConcurrent = 6

    /// A session that stores nothing and gives up quickly.
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 20
        config.httpAdditionalHeaders = ["User-Agent": "MDView link check"]
        return URLSession(configuration: config)
    }()

    /// Checks every link, a few at a time, and calls `onResult` on the main actor as each answer
    /// arrives. Stops early if the surrounding task is cancelled.
    static func checkAll(_ hrefs: [String], onResult: @MainActor (String, Status) -> Void) async {
        await withTaskGroup(of: (String, Status).self) { group in
            var running = 0
            for href in hrefs {
                if running >= maxConcurrent, let (done, status) = await group.next() {
                    running -= 1
                    await onResult(done, status)
                }
                if Task.isCancelled { break }
                group.addTask { (href, await status(of: href)) }
                running += 1
            }
            for await (done, status) in group where !Task.isCancelled {
                await onResult(done, status)
            }
            group.cancelAll()
        }
    }

    static func status(of href: String) async -> Status {
        guard let url = URL(string: href) else { return .broken }
        if url.isFileURL {
            return FileManager.default.fileExists(atPath: url.path) ? .ok : .broken
        }
        return await web(url)
    }

    private static func web(_ url: URL) async -> Status {
        do {
            var code = try await statusCode(url, method: "HEAD")
            if code >= 400 { code = try await statusCode(url, method: "GET") } // some servers refuse HEAD
            return classify(code)
        } catch let error as URLError {
            return classify(error)
        } catch {
            return .unknown
        }
    }

    /// Only the response headers are read; the body is never downloaded.
    private static func statusCode(_ url: URL, method: String) async throws -> Int {
        var request = URLRequest(url: url)
        request.httpMethod = method
        let (bytes, response) = try await session.bytes(for: request)
        bytes.task.cancel()
        return (response as? HTTPURLResponse)?.statusCode ?? 0
    }

    static func classify(_ code: Int) -> Status {
        switch code {
        case 200..<400: return .ok
        case 404, 410: return .broken
        default: return .unknown // 403, 429 and 5xx are often just a server that dislikes bots
        }
    }

    static func classify(_ error: URLError) -> Status {
        switch error.code {
        case .cannotFindHost, .dnsLookupFailed: return .broken
        default: return .unknown
        }
    }
}
