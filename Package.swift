// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Findshot",
    platforms: [.macOS("27.0")],
    products: [
        .executable(name: "findshot", targets: ["findshot"]),
        .executable(name: "FindshotApp", targets: ["FindshotApp"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift", from: "7.9.0"),
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.8.0"),
    ],
    targets: [
        .target(
            name: "FindshotCore",
            dependencies: [.product(name: "GRDB", package: "GRDB.swift")]
        ),
        .executableTarget(
            name: "findshot",
            dependencies: [
                "FindshotCore",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ]
        ),
        .executableTarget(
            name: "FindshotApp",
            dependencies: ["FindshotCore"]
        ),
        .testTarget(
            name: "FindshotCoreTests",
            dependencies: ["FindshotCore"]
        ),
    ]
)
