// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CmuxExtensionKit",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "CmuxExtensionKit",
            targets: ["CmuxExtensionKit"]
        ),
    ],
    dependencies: [
        .package(path: "../CmuxFoundation"),
        .package(path: "../CmuxTmuxPlugin"),
    ],
    targets: [
        .target(
            name: "CmuxExtensionKit",
            dependencies: [
                .product(name: "CmuxFoundation", package: "CmuxFoundation"),
                .product(name: "CmuxTmuxPlugin", package: "CmuxTmuxPlugin"),
            ]
        ),
        .testTarget(
            name: "CmuxExtensionKitTests",
            dependencies: ["CmuxExtensionKit"]
        ),
    ]
)
