// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "CmdrControlSocket",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "CmdrControlSocket",
            targets: ["CmdrControlSocket"]
        ),
    ],
    dependencies: [
        .package(path: "../CmdrCore"),
        .package(path: "../CmdrFoundation"),
        .package(path: "../CmdrSettings"),
    ],
    targets: [
        .target(
            name: "CmdrControlSocketAtomicsC",
            publicHeadersPath: "include"
        ),
        .target(
            name: "CmdrControlSocket",
            dependencies: [
                .product(name: "CmdrCore", package: "CmdrCore"),
                .product(name: "CmdrFoundation", package: "CmdrFoundation"),
                .product(name: "CmdrSettings", package: "CmdrSettings"),
                "CmdrControlSocketAtomicsC",
            ],
            resources: [
                .process("Resources/Localizable.xcstrings"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("ExistentialAny"),
                .enableUpcomingFeature("InternalImportsByDefault"),
            ]
        ),
        .testTarget(
            name: "CmdrControlSocketTests",
            dependencies: [
                "CmdrControlSocket",
                .product(name: "CmdrFoundation", package: "CmdrFoundation"),
                .product(name: "CmdrSettings", package: "CmdrSettings"),
            ]
        ),
    ]
)
