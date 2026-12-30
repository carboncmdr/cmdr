// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CmdrSurfaceCatalogModel",
    platforms: [.macOS(.v14)],
    products: [.library(name: "CmdrSurfaceCatalogModel", targets: ["CmdrSurfaceCatalogModel"])],
    dependencies: [
        .package(path: "../CMDRDebugLog"),
        .package(path: "../CmdrCore"),
        .package(path: "../../Shared/CMDRMobileCore")
    ],
    targets: [
        .target(
            name: "CmdrSurfaceCatalogModel",
            dependencies: ["CMDRDebugLog", "CmdrCore", "CMDRMobileCore"],
            // The files moved out of the app target unchanged; keep its language mode.
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(name: "CmdrSurfaceCatalogModelTests", dependencies: ["CmdrSurfaceCatalogModel"])
    ]
)
