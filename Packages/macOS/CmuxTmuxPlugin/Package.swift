// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CmuxTmuxPlugin",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "CmuxTmuxPlugin",
            targets: ["CmuxTmuxPlugin"]
        ),
    ],
    dependencies: [
        .package(path: "../CmuxFoundation"),
        .package(path: "../CmuxSettings"),
    ],
    targets: [
        .target(
            name: "CmuxTmuxPlugin",
            dependencies: [
                .product(name: "CmuxFoundation", package: "CmuxFoundation"),
                .product(name: "CmuxSettings", package: "CmuxSettings"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("ExistentialAny"),
                .enableUpcomingFeature("InternalImportsByDefault"),
            ]
        ),
    ]
)
