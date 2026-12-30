// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "CmdrFoundation",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "CmdrFoundation",
            targets: ["CmdrFoundation"]
        ),
    ],
    targets: [
        .target(
            name: "CmdrFoundationAtomicsC",
            publicHeadersPath: "include"
        ),
        .target(
            name: "CmdrFoundation",
            dependencies: ["CmdrFoundationAtomicsC"],
            resources: [.process("Resources")],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("ExistentialAny"),
                .enableUpcomingFeature("InternalImportsByDefault"),
            ]
        ),
        .testTarget(
            name: "CmdrFoundationTests",
            dependencies: ["CmdrFoundation"]
        ),
    ]
)
