// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "CmdrAppKitSupportUI",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "CmdrAppKitSupportUI",
            targets: ["CmdrAppKitSupportUI"]
        ),
    ],
    dependencies: [
        .package(path: "../CmdrFoundation"),
        .package(path: "../CmdrWorkspaces"),
    ],
    targets: [
        .target(
            name: "CmdrAppKitSupportUI",
            dependencies: [
                "CmdrFoundation",
                "CmdrWorkspaces",
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("ExistentialAny"),
                .enableUpcomingFeature("InternalImportsByDefault"),
            ]
        ),
        .testTarget(
            name: "CmdrAppKitSupportUITests",
            dependencies: ["CmdrAppKitSupportUI"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("ExistentialAny"),
                .enableUpcomingFeature("InternalImportsByDefault"),
            ]
        ),
    ]
)
