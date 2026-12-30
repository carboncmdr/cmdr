// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "CmdrExtensionSidebarExamples",
    platforms: [.macOS(.v14)],
    products: [
        .library(
            name: "CmdrExtensionSidebarExamples",
            targets: ["CmdrExtensionSidebarExamples"]
        ),
    ],
    dependencies: [
        .package(path: "../../Packages/macOS/CmdrSidebarProviderKit"),
    ],
    targets: [
        .target(
            name: "CmdrExtensionSidebarExamples",
            dependencies: ["CmdrSidebarProviderKit"]
        ),
        .testTarget(
            name: "CmdrExtensionSidebarExamplesTests",
            dependencies: ["CmdrExtensionSidebarExamples"]
        ),
    ]
)
