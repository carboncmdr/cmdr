// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "CmdrWindowing",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "CmdrWindowing",
            targets: ["CmdrWindowing"]
        ),
    ],
    targets: [
        .target(
            name: "CmdrWindowing",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("ExistentialAny"),
                .enableUpcomingFeature("InternalImportsByDefault"),
            ]
        ),
        .testTarget(
            name: "CmdrWindowingTests",
            dependencies: ["CmdrWindowing"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("ExistentialAny"),
                .enableUpcomingFeature("InternalImportsByDefault"),
            ]
        ),
    ]
)
