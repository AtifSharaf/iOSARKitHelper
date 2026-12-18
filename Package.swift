// swift-tools-version:6.0

import PackageDescription

let package = Package(
    name: "ARKitPreviewHelper",
    platforms: [
        .iOS(.v15),
        // macOS is declared only so the platform-neutral download/cache layer can be unit tested with `swift test`.
        .macOS(.v12),
    ],
    products: [
        .library(
            name: "ARKitPreviewHelper",
            targets: ["ARKitPreviewHelper"]),
    ],
    targets: [
        .target(name: "ARKitPreviewHelper"),
        .testTarget(
            name: "ARKitPreviewHelperTests",
            dependencies: ["ARKitPreviewHelper"]),
    ]
)
