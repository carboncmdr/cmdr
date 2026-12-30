// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "CmdrWorkspaces",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "CmdrWorkspaces",
            targets: ["CmdrWorkspaces"]
        ),
    ],
    dependencies: [
        .package(path: "../CmdrFoundation"),
        // WorkspaceGroupNewPlacement (the typed setting value for new
        // in-group workspace placement) is owned by CmdrSettings.
        .package(path: "../CmdrSettings"),
        // Bonsplit drives the Window/ tmux pane-overlay geometry.
        .package(path: "../../../vendor/bonsplit"),
        // CMDRDebugLog backs the Session/ snapshot-restore logging.
        .package(path: "../CMDRDebugLog"),
        // CmdrTestSupport backs FileOpen/ PreferredEditorService UI-test capture.
        .package(path: "../CmdrTestSupport"),
        // CMDRAgentLaunch owns the OMX HUD command match the Session/ restore policy shares with the CLI.
        .package(path: "../CMDRAgentLaunch"),
    ],
    targets: [
        .target(
            name: "CmdrWorkspaces",
            dependencies: [
                .product(name: "CmdrFoundation", package: "CmdrFoundation"),
                .product(name: "CmdrSettings", package: "CmdrSettings"),
                .product(name: "Bonsplit", package: "bonsplit"),
                .product(name: "CMDRDebugLog", package: "CMDRDebugLog"),
                .product(name: "CmdrTestSupport", package: "CmdrTestSupport"),
                .product(name: "CMDRAgentLaunch", package: "CMDRAgentLaunch"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("ExistentialAny"),
                .enableUpcomingFeature("InternalImportsByDefault"),
            ]
        ),
        .testTarget(
            name: "CmdrWorkspacesTests",
            dependencies: [
                "CmdrWorkspaces",
                .product(name: "CmdrFoundation", package: "CmdrFoundation"),
                .product(name: "Bonsplit", package: "bonsplit"),
                .product(name: "CmdrTestSupport", package: "CmdrTestSupport"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("ExistentialAny"),
                .enableUpcomingFeature("InternalImportsByDefault"),
            ]
        ),
    ]
)
