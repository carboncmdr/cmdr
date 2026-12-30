// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "CmdrTerminal",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "CmdrTerminal",
            targets: ["CmdrTerminal"]
        ),
        // Lets other packages' test targets that link CmdrTerminal satisfy the
        // libghostty symbols the same way CmdrTerminalTests does.
        .library(
            name: "CmdrTerminalGhosttyRuntimeTestStubs",
            targets: ["CmdrTerminalGhosttyRuntimeTestStubs"]
        ),
    ],
    dependencies: [
        .package(path: "../CmdrFoundation"),
        .package(path: "../CmdrTerminalCore"),
        .package(path: "../CMDRDebugLog"),
        .package(path: "../CMDRAgentLaunch"),
        .package(path: "../../Shared/CMDRMobileCore"),
        .package(path: "../../Shared/CmdrTerminalPrediction"),
        .package(path: "../../Shared/CmdrGhosttyKit"),
        .package(path: "../../../vendor/bonsplit"),
    ],
    targets: [
        .target(
            name: "CmdrTerminal",
            dependencies: [
                .product(name: "CmdrFoundation", package: "CmdrFoundation"),
                .product(name: "CmdrTerminalCore", package: "CmdrTerminalCore"),
                .product(name: "CmdrGhosttyKit", package: "CmdrGhosttyKit"),
                .product(name: "CMDRDebugLog", package: "CMDRDebugLog"),
                .product(name: "CMDRAgentLaunch", package: "CMDRAgentLaunch"),
                .product(name: "CMDRMobileCore", package: "CMDRMobileCore"),
                .product(name: "CmdrTerminalPrediction", package: "CmdrTerminalPrediction"),
                .product(name: "Bonsplit", package: "bonsplit"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("ExistentialAny"),
                .enableUpcomingFeature("InternalImportsByDefault"),
            ]
        ),
        // Test-only stand-in for the @_silgen_name libghostty symbol bound by
        // CmdrTerminalCore's GhosttyRuntimeCInterop: SwiftPM cannot link the
        // GhosttyKit macOS archive (its binary lacks the lib prefix), so the
        // test runner satisfies the link with a stub. The app links the real
        // GhosttyKit. Named distinctly from CmdrTerminalCore's own
        // GhosttyRuntimeTestStubs target (a different implementation for a
        // different test suite): SwiftPM target names must be unique across
        // the whole resolved graph, and both packages resolve together in
        // cmdr.xcworkspace.
        .target(
            name: "CmdrTerminalGhosttyRuntimeTestStubs",
            path: "Tests/GhosttyRuntimeTestStubs"
        ),
        .testTarget(
            name: "CmdrTerminalTests",
            dependencies: [
                "CmdrTerminal",
                "CmdrTerminalGhosttyRuntimeTestStubs",
                .product(name: "CmdrTerminalCore", package: "CmdrTerminalCore"),
                .product(name: "CmdrGhosttyKit", package: "CmdrGhosttyKit"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("ExistentialAny"),
                .enableUpcomingFeature("InternalImportsByDefault"),
            ]
        ),
    ]
)
