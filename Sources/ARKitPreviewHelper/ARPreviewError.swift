import Foundation

/// Errors reported while loading or presenting an AR Quick Look preview.
public enum ARPreviewError: Error, Sendable, Equatable {
    /// The URL is neither http(s) nor an existing local file.
    case unsupportedURL
    /// The network request failed (no connection, timeout, ...).
    case downloadFailed
    /// The server answered with a non-2xx status code.
    case badStatusCode(Int)
    /// The downloaded file could not be stored in the cache.
    case storageFailed
    /// The file was loaded but Quick Look cannot display it on this device.
    case unsupported
    /// The load was cancelled, either by `cancel()` or because the user dismissed the loading screen.
    case cancelled
}

extension ARPreviewError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .unsupportedURL: "The AR model URL is not supported."
        case .downloadFailed: "The AR model could not be downloaded."
        case .badStatusCode(let code): "The AR model download failed with HTTP status \(code)."
        case .storageFailed: "The AR model could not be saved on the device."
        case .unsupported: "This device cannot display the AR model."
        case .cancelled: "Loading the AR model was cancelled."
        }
    }
}
