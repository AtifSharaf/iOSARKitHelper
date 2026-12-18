#if os(iOS)
import QuickLook
import UIKit

/// Loads an AR model and presents it in AR Quick Look on top of a view controller.
///
/// All UIKit work happens on the main actor. Earlier versions called the completion of a
/// `URLSession` download task directly, so a failed download dismissed the loading screen and
/// presented the error alert from a background thread, which crashed in UIKit.
///
/// ```swift
/// lazy var arPresenter: ARQuickLookPresenter = {
///     let presenter = ARQuickLookPresenter(presentingViewController: self)
///     presenter.makeLoadingViewController = { LoadingViewController() }
///     presenter.onError = { [weak self] url, error in self?.showError(error) }
///     return presenter
/// }()
///
/// arPresenter.present(url: modelURL)
/// ```
@MainActor
public final class ARQuickLookPresenter {
    /// The view controller the loading screen and the preview are presented from.
    public weak var presentingViewController: UIViewController?
    /// Builds the screen shown while a model downloads. Not used when the model is already cached.
    public var makeLoadingViewController: (() -> UIViewController)?
    /// Called on the main actor when a load fails. Not called for `.cancelled`.
    public var onError: ((URL, ARPreviewError) -> Void)?
    /// Called on the main actor after the preview is presented.
    public var onPresent: ((URL) -> Void)?
    /// Whether the user may pinch to resize the model in AR.
    public var allowsContentScaling = true

    private let loader: ARModelLoader
    private var currentTask: Task<Void, Never>?
    private var currentTaskID: UUID?
    private weak var loadingViewController: UIViewController?

    public init(presentingViewController: UIViewController?, loader: ARModelLoader = .shared) {
        self.presentingViewController = presentingViewController
        self.loader = loader
    }

    /// Whether a model is currently loading.
    public var isLoading: Bool { currentTask != nil }

    /// Loads the model at `url` and presents it.
    ///
    /// Ignored while another model is loading with its loading screen on screen. If the user
    /// swiped that loading screen away, the old load is cancelled and this one starts.
    public func present(url: URL) {
        if currentTask != nil {
            if loadingViewController?.presentingViewController != nil { return }
            currentTask?.cancel()
        }
        let id = UUID()
        currentTaskID = id
        currentTask = Task { [weak self] in
            await self?.load(url: url)
            guard let self, self.currentTaskID == id else { return }
            self.currentTask = nil
            self.currentTaskID = nil
        }
    }

    /// Cancels the current load and removes the loading screen.
    public func cancel() {
        currentTask?.cancel()
    }

    // MARK: - Private

    private func load(url: URL) async {
        // A cached model opens straight away, without flashing the loading screen.
        if let cached = loader.cachedFileURL(for: url) {
            await showPreview(fileURL: cached, originalURL: url, animated: true)
            return
        }

        let download = Task { try await loader.fileURL(for: url) }

        var loadingVC: UIViewController?
        if let makeLoadingViewController, let host = topPresenter() {
            let vc = makeLoadingViewController()
            loadingVC = vc
            loadingViewController = vc
            await host.presentAsync(vc, animated: true)
        }

        let result = await withTaskCancellationHandler {
            await download.result
        } onCancel: {
            download.cancel()
        }

        let loadingWasDismissedElsewhere = loadingVC != nil && loadingVC?.presentingViewController == nil
        if let loadingVC, loadingVC.presentingViewController != nil {
            await loadingVC.dismissAsync(animated: false)
        }

        if Task.isCancelled || loadingWasDismissedElsewhere {
            return
        }

        switch result {
        case .success(let fileURL):
            await showPreview(fileURL: fileURL, originalURL: url, animated: loadingVC == nil)
        case .failure(let error as ARPreviewError):
            report(error, for: url)
        case .failure:
            report(.downloadFailed, for: url)
        }
    }

    private func showPreview(fileURL: URL, originalURL: URL, animated: Bool) async {
        guard QLPreviewController.canPreview(fileURL as NSURL) else {
            report(.unsupported, for: originalURL)
            return
        }
        guard let host = topPresenter() else { return }
        let preview = ARQuickLookPreviewController(fileURL: fileURL, allowsContentScaling: allowsContentScaling)
        await host.presentAsync(preview, animated: animated)
        onPresent?(originalURL)
    }

    private func report(_ error: ARPreviewError, for url: URL) {
        guard error != .cancelled else { return }
        onError?(url, error)
    }

    /// The top-most view controller above `presentingViewController` that can present, so the
    /// preview never collides with an alert or sheet already on screen.
    private func topPresenter() -> UIViewController? {
        guard var vc = presentingViewController, vc.viewIfLoaded?.window != nil else { return nil }
        while let presented = vc.presentedViewController, !presented.isBeingDismissed {
            vc = presented
        }
        return vc
    }
}

private extension UIViewController {
    func presentAsync(_ vc: UIViewController, animated: Bool) async {
        await withCheckedContinuation { continuation in
            present(vc, animated: animated) { continuation.resume() }
        }
    }

    func dismissAsync(animated: Bool) async {
        await withCheckedContinuation { continuation in
            dismiss(animated: animated) { continuation.resume() }
        }
    }
}
#endif
