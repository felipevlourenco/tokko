// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "TokensLeft",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "TokensLeft", path: "Sources/TokensLeft"),
        .testTarget(name: "TokensLeftTests", dependencies: ["TokensLeft"], path: "Tests/TokensLeftTests"),
    ]
)
