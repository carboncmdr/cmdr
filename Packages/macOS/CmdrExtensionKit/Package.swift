// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CmdrExtensionKit",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "CmdrExtensionKit",
            targets: ["CmdrExtensionKit"]
        ),
    ],
    dependencies: [
        .package(path: "../CmdrFoundation"),
    ],
    targets: [
        .target(
            name: "CmdrExtensionKit",
            dependencies: [
                .product(name: "CmdrFoundation", package: "CmdrFoundation"),
            ]
        ),
        .testTarget(
            name: "CmdrExtensionKitTests",
            dependencies: ["CmdrExtensionKit"]
        ),
    ]
)
