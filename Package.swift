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
            dependencies: ["TokkoShared", .product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/Tokko",
            // scripts/build-app.sh copies Sparkle.framework into Contents/Frameworks
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        // What the app and its widget both need.
        .target(name: "TokkoShared", path: "Sources/TokkoShared"),
        // Packaged by scripts/build-app.sh as an app extension.
        .executableTarget(
            name: "TokkoWidget",
            dependencies: ["TokkoShared"],
            path: "Sources/TokkoWidget",
            swiftSettings: [.unsafeFlags(["-application-extension"])],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-e", "-Xlinker", "_NSExtensionMain", "-Xlinker", "-application_extension"])]
        ),
        .testTarget(name: "TokkoTests", dependencies: ["Tokko"], path: "Tests/TokkoTests"),
    ]
)
