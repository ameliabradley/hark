// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Hark",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Hark",
            path: "Sources/Hark",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "HarkTests",
            dependencies: ["Hark"],
            path: "Tests/HarkTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
