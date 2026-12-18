#if os(iOS)
import ARKit
import QuickLook
import UIKit

/// A `QLPreviewController` that shows a single local AR model.
///
/// `QLPreviewController.dataSource` is a weak reference, so the controller acts as its own data source
/// and keeps the preview item alive for as long as it is on screen.
public final class ARQuickLookPreviewController: QLPreviewController, QLPreviewControllerDataSource {
    private let item: any QLPreviewItem

    /// - Parameters:
    ///   - fileURL: Local file to show.
    ///   - allowsContentScaling: Whether the user may pinch to resize the model in AR.
    ///   - canonicalWebPageURL: URL shared when the user taps the share button instead of the raw file.
    public init(fileURL: URL, allowsContentScaling: Bool = true, canonicalWebPageURL: URL? = nil) {
        let arItem = ARQuickLookPreviewItem(fileAt: fileURL)
        arItem.allowsContentScaling = allowsContentScaling
        arItem.canonicalWebPageURL = canonicalWebPageURL
        self.item = arItem
        super.init(nibName: nil, bundle: nil)
        dataSource = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    public func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }

    public func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> any QLPreviewItem {
        item
    }
}
#endif
