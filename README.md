# ARKitPreviewHelper

Download an AR model (`.usdz`, `.reality`) and show it in AR Quick Look from UIKit.

Requires iOS 15+, Swift 6 tools.

## Usage

```swift
import ARKitPreviewHelper

final class ProductViewController: UIViewController {
    private lazy var arPresenter: ARQuickLookPresenter = {
        let presenter = ARQuickLookPresenter(presentingViewController: self)
        // Optional: shown only while a model downloads (cached models open straight away).
        presenter.makeLoadingViewController = { LoadingViewController() }
        presenter.onError = { [weak self] url, error in
            self?.showAlert(error.localizedDescription)
        }
        return presenter
    }()

    func showModel(at url: URL) {
        arPresenter.present(url: url)
    }
}
```

Everything the presenter does to UIKit runs on the main actor. While a model loads, further
`present(url:)` calls are ignored; if the user swipes the loading screen away, the load is
cancelled and no preview pops up later.

### Lower-level pieces

- `ARModelLoader` (actor): `fileURL(for:)` downloads into `Caches/ARKitPreviewHelper/<hash>/<file>`,
  rejects non-2xx responses, shares concurrent downloads of one URL and re-downloads after
  `maxCacheAge` (7 days by default). `cachedFileURL(for:)` checks the cache without the network.
- `ARQuickLookPreviewController`: a `QLPreviewController` for one local file, using
  `ARQuickLookPreviewItem`. It is its own data source, so the item stays alive while it is shown.

## Migrating from 0.x / 1.x

| Before | Now |
| --- | --- |
| `ARKitPreviewHelperable` / `ARKitResourceLoadable` + `ARKitPreviewPresenter` conformance | hold an `ARQuickLookPresenter` |
| `var arLoadingVC` + `createARLoadingViewController()` | `presenter.makeLoadingViewController` |
| `loadARModelForURL(url:)` / `presentARResourceForURL(url:)` | `presenter.present(url:)` |
| `handleARError(url:error:)` | `presenter.onError` |
| `ARKitHandlerPreviewPresentorError` | `ARPreviewError` |

Models cached by older versions (in `Caches/<file name>`, tracked in `UserDefaults`) are not reused.

## Tests

`swift test` runs the loader tests on macOS.
