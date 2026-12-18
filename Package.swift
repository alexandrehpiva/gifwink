// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Gifwink",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "GifwinkCore", targets: ["GifwinkCore"]),
        .executable(name: "Gifwink", targets: ["Gifwink"]),
    ],
    targets: [
        .target(
            name: "GifwinkCore",
            resources: [.copy("Locales")],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .executableTarget(
            name: "Gifwink",
            dependencies: ["GifwinkCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "GifwinkCoreTests",
            dependencies: ["GifwinkCore"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
    ]
)
