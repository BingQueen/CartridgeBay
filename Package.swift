// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "CartridgeBay",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "CartridgeBayCore",
            targets: ["CartridgeBayCore"]
        ),
        .executable(
            name: "CartridgeBayApp",
            targets: ["CartridgeBayApp"]
        )
    ],
    targets: [
        .target(
            name: "CartridgeBayCore",
            path: "Sources/CartridgeBayCore"
        ),
        .executableTarget(
            name: "CartridgeBayApp",
            dependencies: ["CartridgeBayCore"],
            path: "Sources/CartridgeBayApp"
        ),
        .testTarget(
            name: "CartridgeBayCoreTests",
            dependencies: ["CartridgeBayCore"],
            path: "Tests/CartridgeBayCoreTests"
        )
    ]
)
