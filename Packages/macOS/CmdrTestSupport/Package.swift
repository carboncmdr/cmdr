// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "CmdrTestSupport",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "CmdrTestSupport",
            targets: ["CmdrTestSupport"]
        ),
    ],
    targets: [
        .target(
            name: "CmdrTestSupport",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("ExistentialAny"),
                .enableUpcomingFeature("InternalImportsByDefault"),
            ]
        ),
        .testTarget(
            name: "CmdrTestSupportTests",
            dependencies: ["CmdrTestSupport"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("ExistentialAny"),
                .enableUpcomingFeature("InternalImportsByDefault"),
            ]
        ),
    ]
)
