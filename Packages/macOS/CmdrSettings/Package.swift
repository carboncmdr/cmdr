// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "CmdrSettings",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "CmdrSettings",
            targets: ["CmdrSettings"]
        ),
    ],
    dependencies: [
        .package(path: "../CmdrFoundation"),
        .package(path: "../CmdrCore"),
    ],
    targets: [
        .target(
            name: "CmdrSettings",
            dependencies: [
                .product(name: "CmdrFoundation", package: "CmdrFoundation"),
                .product(name: "CmdrCore", package: "CmdrCore"),
            ],
            resources: [
                .copy("Resources/CustomSidebarTemplates"),
            ]
        ),
        .testTarget(
            name: "CmdrSettingsTests",
            dependencies: ["CmdrSettings"]
        ),
    ]
)
