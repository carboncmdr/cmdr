// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "CmdrSidebar",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "CmdrSidebar",
            targets: ["CmdrSidebar"]
        ),
    ],
    dependencies: [
        .package(path: "../CmdrFoundation"),
        .package(path: "../CmdrSwiftRender"),
        // CmdrExtensionKit backs the ExtensionHost/ sidebar-extension host view
        // and browser presenter.
        .package(path: "../CmdrExtensionKit"),
    ],
    targets: [
        .target(
            name: "CmdrSidebar",
            dependencies: [
                .product(name: "CmdrFoundation", package: "CmdrFoundation"),
                .product(name: "CmdrSwiftRender", package: "CmdrSwiftRender"),
                .product(name: "CmdrExtensionKit", package: "CmdrExtensionKit"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("ExistentialAny"),
                .enableUpcomingFeature("InternalImportsByDefault"),
            ]
        ),
        .testTarget(
            name: "CmdrSidebarTests",
            dependencies: [
                "CmdrSidebar",
                .product(name: "CmdrFoundation", package: "CmdrFoundation"),
                .product(name: "CmdrSwiftRender", package: "CmdrSwiftRender"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("ExistentialAny"),
                .enableUpcomingFeature("InternalImportsByDefault"),
            ]
        ),
    ]
)
