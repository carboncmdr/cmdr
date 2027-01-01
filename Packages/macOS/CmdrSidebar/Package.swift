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
        // CmdrExtensionKit backs the ExtensionHost/ sidebar-extension host view
        // and browser presenter (live ExtensionKit sidebar plugin host).
        .package(path: "../CmdrExtensionKit"),
    ],
    targets: [
        .target(
            name: "CmdrSidebar",
            dependencies: [
                .product(name: "CmdrFoundation", package: "CmdrFoundation"),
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
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("ExistentialAny"),
                .enableUpcomingFeature("InternalImportsByDefault"),
            ]
        ),
    ]
)
