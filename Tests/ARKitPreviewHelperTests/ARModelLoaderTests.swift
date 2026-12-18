import Foundation
import Testing
@testable import ARKitPreviewHelper

/// Serves canned responses keyed by URL, and counts requests.
final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    struct Stub: Sendable {
        var status: Int
        var body: Data
    }

    nonisolated(unsafe) static var stubs: [URL: Stub] = [:]
    nonisolated(unsafe) static var requestCount: [URL: Int] = [:]
    static let lock = NSLock()

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let url = request.url!
        let stub = Self.lock.withLock {
            Self.requestCount[url, default: 0] += 1
            return Self.stubs[url]
        }
        guard let stub else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        let response = HTTPURLResponse(url: url, statusCode: stub.status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: stub.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite(.serialized)
struct ARModelLoaderTests {
    let cacheDirectory: URL
    let loader: ARModelLoader

    init() {
        cacheDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ARModelLoaderTests-\(UUID().uuidString)", isDirectory: true)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        loader = ARModelLoader(session: URLSession(configuration: config), cacheDirectory: cacheDirectory)
        StubURLProtocol.lock.withLock {
            StubURLProtocol.stubs = [:]
            StubURLProtocol.requestCount = [:]
        }
    }

    private func stub(_ url: URL, status: Int = 200, body: String = "model") {
        StubURLProtocol.lock.withLock {
            StubURLProtocol.stubs[url] = .init(status: status, body: Data(body.utf8))
        }
    }

    private func requests(_ url: URL) -> Int {
        StubURLProtocol.lock.withLock { StubURLProtocol.requestCount[url, default: 0] }
    }

    @Test func downloadsKeepsExtensionAndCaches() async throws {
        let url = URL(string: "https://example.com/models/chair.usdz")!
        stub(url, body: "chair")

        let file = try await loader.fileURL(for: url)
        #expect(file.lastPathComponent == "chair.usdz")
        #expect(try String(contentsOf: file, encoding: .utf8) == "chair")
        #expect(loader.cachedFileURL(for: url)?.resolvingSymlinksInPath() == file.resolvingSymlinksInPath())

        _ = try await loader.fileURL(for: url)
        #expect(requests(url) == 1)
    }

    @Test func sameFileNameFromDifferentURLsDoesNotCollide() async throws {
        let a = URL(string: "https://example.com/a/model.usdz")!
        let b = URL(string: "https://example.com/b/model.usdz")!
        stub(a, body: "A")
        stub(b, body: "B")

        let fileA = try await loader.fileURL(for: a)
        let fileB = try await loader.fileURL(for: b)
        #expect(fileA != fileB)
        #expect(try String(contentsOf: fileA, encoding: .utf8) == "A")
        #expect(try String(contentsOf: fileB, encoding: .utf8) == "B")
    }

    @Test func non2xxStatusIsAnErrorAndNotCached() async {
        let url = URL(string: "https://example.com/missing.usdz")!
        stub(url, status: 404, body: "<html>not found</html>")

        await #expect(throws: ARPreviewError.badStatusCode(404)) {
            try await loader.fileURL(for: url)
        }
        #expect(loader.cachedFileURL(for: url) == nil)
    }

    @Test func networkFailureIsDownloadFailed() async {
        let url = URL(string: "https://example.com/offline.usdz")!
        await #expect(throws: ARPreviewError.downloadFailed) {
            try await loader.fileURL(for: url)
        }
    }

    @Test func unsupportedSchemeIsRejected() async {
        await #expect(throws: ARPreviewError.unsupportedURL) {
            try await loader.fileURL(for: URL(string: "ftp://example.com/a.usdz")!)
        }
    }

    @Test func existingLocalFileIsReturnedAsIs() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).usdz")
        try Data("x".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        #expect(try await loader.fileURL(for: file) == file)
    }

    @Test func expiredCacheIsDownloadedAgain() async throws {
        let shortLived = ARModelLoader(
            session: URLSession(configuration: {
                let c = URLSessionConfiguration.ephemeral
                c.protocolClasses = [StubURLProtocol.self]
                return c
            }()),
            cacheDirectory: cacheDirectory,
            maxCacheAge: 60
        )
        let url = URL(string: "https://example.com/old.usdz")!
        stub(url)

        let file = try await shortLived.fileURL(for: url)
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(-120)], ofItemAtPath: file.path)
        #expect(shortLived.cachedFileURL(for: url) == nil)

        _ = try await shortLived.fileURL(for: url)
        #expect(requests(url) == 2)
    }

    @Test func concurrentRequestsShareOneDownload() async throws {
        let url = URL(string: "https://example.com/shared.usdz")!
        stub(url)

        async let first = loader.fileURL(for: url)
        async let second = loader.fileURL(for: url)
        let (a, b) = try await (first, second)
        #expect(a == b)
        #expect(requests(url) == 1)
    }
}
