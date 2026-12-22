// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "RetroMac",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "RetroMacCore",
            targets: ["RetroMacCore"]
        ),
        .executable(
            name: "RetroMacApp",
            targets: ["RetroMacApp"]
        )
    ],
    targets: [
        .target(
            name: "RetroMacCore",
            path: "Sources/RetroMacCore"
        ),
        .executableTarget(
            name: "RetroMacApp",
            dependencies: ["RetroMacCore"],
            path: "Sources/RetroMacApp"
        ),
        .testTarget(
            name: "RetroMacCoreTests",
            dependencies: ["RetroMacCore"],
            path: "Tests/RetroMacCoreTests"
        )
    ]
)
