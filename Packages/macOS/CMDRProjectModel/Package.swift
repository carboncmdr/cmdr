// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CMDRProjectModel",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "CMDRProjectModel",
            targets: ["CMDRProjectModel"]
        ),
        .executable(
            name: "cmdr-project-dump",
            targets: ["CMDRProjectDump"]
        ),
    ],
    targets: [
        .target(
            name: "CMDRProjectModel"
        ),
        .executableTarget(
            name: "CMDRProjectDump",
            dependencies: ["CMDRProjectModel"]
        ),
        .testTarget(
            name: "CMDRProjectModelTests",
            dependencies: ["CMDRProjectModel"]
        ),
    ]
)
