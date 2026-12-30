// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CmdrSidebarProviderKit",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "CmdrSidebarProviderKit",
            targets: ["CmdrSidebarProviderKit"]
        ),
    ],
    dependencies: [
        .package(path: "../CmdrFoundation"),
    ],
    targets: [
        .target(
            name: "CmdrSidebarProviderKit",
            dependencies: ["CmdrFoundation"]
        ),
    ]
)
