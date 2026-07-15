// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "IconFit",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "IconFitCore", targets: ["IconFitCore"]),
        .executable(name: "iconfit", targets: ["IconFitCLI"]),
        .executable(name: "IconFitApp", targets: ["IconFitApp"]),
    ],
    targets: [
        .target(name: "IconFitCore"),
        .executableTarget(name: "IconFitCLI", dependencies: ["IconFitCore"]),
        .executableTarget(name: "IconFitApp", dependencies: ["IconFitCore"]),
        .testTarget(name: "IconFitCoreTests", dependencies: ["IconFitCore"]),
    ]
)
