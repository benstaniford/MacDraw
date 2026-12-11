// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MacDraw",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "MacDraw",
            path: "Sources/MacDraw"
        ),
        .testTarget(
            name: "MacDrawTests",
            dependencies: ["MacDraw"],
            path: "Tests/MacDrawTests"
        ),
    ]
)
