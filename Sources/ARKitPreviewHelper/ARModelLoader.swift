import CryptoKit
import Foundation

/// Downloads AR model files (usdz, reality, ...) and keeps them in an on-disk cache.
///
/// - Each remote URL maps to its own cache folder, so two models that share a file name never overwrite each other.
/// - Concurrent requests for the same URL share one download.
/// - Cached files older than `maxCacheAge` are downloaded again, so updated models reach users.
public actor ARModelLoader {
    public static let shared = ARModelLoader()

    private let session: URLSession
    private let cacheDirectory: URL
    private let maxCacheAge: TimeInterval
    private var inFlight: [URL: Task<URL, any Error>] = [:]

    /// - Parameters:
    ///   - session: Session used for downloads.
    ///   - cacheDirectory: Folder for cached models. Defaults to `Caches/ARKitPreviewHelper`.
    ///   - maxCacheAge: Age after which a cached model is downloaded again. Defaults to 7 days.
    public init(
        session: URLSession = .shared,
        cacheDirectory: URL? = nil,
        maxCacheAge: TimeInterval = 7 * 24 * 60 * 60
    ) {
        self.session = session
        self.cacheDirectory = cacheDirectory ?? FileManager.default
            .urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ARKitPreviewHelper", isDirectory: true)
        self.maxCacheAge = maxCacheAge
    }

    /// Returns a local file for `url` without touching the network, or `nil` if it has to be downloaded.
    public nonisolated func cachedFileURL(for url: URL) -> URL? {
        if url.isFileURL {
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }
        guard Self.isRemote(url) else { return nil }
        let folder = cacheFolder(for: url)
        guard let file = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey]
        ).first else { return nil }
        let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        if let modified, Date().timeIntervalSince(modified) > maxCacheAge {
            return nil
        }
        return file
    }

    /// Returns a local file for `url`, downloading it if it is not cached.
    public func fileURL(for url: URL) async throws(ARPreviewError) -> URL {
        if let cached = cachedFileURL(for: url) {
            return cached
        }
        guard Self.isRemote(url) else { throw .unsupportedURL }

        let task: Task<URL, any Error>
        if let existing = inFlight[url], !existing.isCancelled {
            task = existing
        } else {
            task = Task { try await self.download(url) }
            inFlight[url] = task
        }
        defer {
            if inFlight[url] == task { inFlight[url] = nil }
        }

        do {
            return try await withTaskCancellationHandler {
                try await task.value
            } onCancel: {
                task.cancel()
            }
        } catch let error as ARPreviewError {
            throw error
        } catch is CancellationError {
            throw .cancelled
        } catch let error as URLError where error.code == .cancelled {
            throw .cancelled
        } catch {
            throw .downloadFailed
        }
    }

    /// Deletes every cached model.
    public func removeAll() throws {
        if FileManager.default.fileExists(atPath: cacheDirectory.path) {
            try FileManager.default.removeItem(at: cacheDirectory)
        }
    }

    // MARK: - Private

    private func download(_ url: URL) async throws -> URL {
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        let (tempURL, response) = try await session.download(for: request)
        defer { try? FileManager.default.removeItem(at: tempURL) }

        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw ARPreviewError.badStatusCode(http.statusCode)
        }
        try Task.checkCancellation()

        let folder = cacheFolder(for: url)
        let destination = folder.appendingPathComponent(Self.fileName(for: url, response: response))
        do {
            let fm = FileManager.default
            if fm.fileExists(atPath: folder.path) {
                try fm.removeItem(at: folder)
            }
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            try fm.moveItem(at: tempURL, to: destination)
        } catch {
            throw ARPreviewError.storageFailed
        }
        return destination
    }

    private nonisolated func cacheFolder(for url: URL) -> URL {
        let digest = SHA256.hash(data: Data(url.absoluteString.utf8))
        let key = digest.prefix(16).map { String(format: "%02x", $0) }.joined()
        return cacheDirectory.appendingPathComponent(key, isDirectory: true)
    }

    /// Quick Look picks the viewer from the file extension, so keep the original one.
    private static func fileName(for url: URL, response: URLResponse) -> String {
        let last = url.lastPathComponent
        if !last.isEmpty, last != "/", !url.pathExtension.isEmpty {
            return last
        }
        return response.suggestedFilename ?? "model.usdz"
    }

    private static func isRemote(_ url: URL) -> Bool {
        let scheme = url.scheme?.lowercased()
        return scheme == "http" || scheme == "https"
    }
}
