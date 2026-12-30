// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CmdrTerminalSizing",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [.library(name: "CmdrTerminalSizing", targets: ["CmdrTerminalSizing"])],
    targets: [
        .target(name: "CmdrTerminalSizing"),
        .testTarget(name: "CmdrTerminalSizingTests", dependencies: ["CmdrTerminalSizing"])
    ],
    swiftLanguageModes: [.v6]
)
