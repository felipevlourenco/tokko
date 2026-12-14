// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Tokko",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.11.0"),
    ],
    targets: [
        .executableTarget(
            name: "Tokko",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/Tokko",
            // scripts/build-app.sh copies Sparkle.framework into Contents/Frameworks
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(name: "TokkoTests", dependencies: ["Tokko"], path: "Tests/TokkoTests"),
    ]
)
