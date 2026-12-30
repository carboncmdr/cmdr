// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "CmdrSettingsUI",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "CmdrSettingsUI",
            targets: ["CmdrSettingsUI"]
        ),
    ],
    dependencies: [
        .package(path: "../../Shared/CMDRMobileCore"),
        .package(path: "../CmdrFoundation"),
        .package(path: "../CmdrSettings"),
    ],
    targets: [
        .target(
            name: "CmdrSettingsUI",
            dependencies: [
                "CMDRMobileCore",
                .product(name: "CmdrFoundation", package: "CmdrFoundation"),
                .product(name: "CmdrSettings", package: "CmdrSettings"),
            ],
            resources: [
                .process("Resources/Localizable.xcstrings"),
                .copy("Resources/CustomSidebars"),
                .copy("Resources/CustomSidebarTemplatePreviews"),
            ]
        ),
        .testTarget(
            name: "CmdrSettingsUITests",
            dependencies: [
                "CMDRMobileCore",
                "CmdrSettingsUI",
                "CmdrSettings",
                .product(name: "CmdrFoundation", package: "CmdrFoundation"),
            ]
        ),
    ]
)
