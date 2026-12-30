// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "CmdrCore",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "CmdrCore",
            targets: ["CmdrCore"]
        ),
    ],
    dependencies: [
        .package(path: "../CmdrFoundation"),
        .package(path: "../CmdrAgentDeliveryCore"),
    ],
    targets: [
        .target(
            name: "CmdrCore",
            dependencies: [
                .product(name: "CmdrFoundation", package: "CmdrFoundation"),
                .product(name: "CmdrAgentDeliveryCore", package: "CmdrAgentDeliveryCore"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("ExistentialAny"),
                .enableUpcomingFeature("InternalImportsByDefault"),
            ]
        ),
        .testTarget(
            name: "CmdrCoreTests",
            dependencies: ["CmdrCore"]
        ),
    ]
)
