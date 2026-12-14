// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Tokko",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "Tokko", path: "Sources/Tokko"),
        .testTarget(name: "TokkoTests", dependencies: ["Tokko"], path: "Tests/TokkoTests"),
    ]
)
