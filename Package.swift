// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Localshot",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Localshot", targets: ["Localshot"])
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.9.2")
    ],
    targets: [
        .executableTarget(
            name: "Localshot",
            dependencies: [
                .product(name: "Sparkle", package: "Sparkle")
            ],
            path: "Sources/Localshot"
        )
    ]
)
