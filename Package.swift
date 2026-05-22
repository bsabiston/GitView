// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "GitView",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "GitView", targets: ["GitView"])
    ],
    targets: [
        .executableTarget(
            name: "GitView"
        )
    ]
)
