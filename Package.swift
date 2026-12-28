// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "CueCard",
    platforms: [.macOS("26.0")],
    targets: [
        .target(name: "CueCore", path: "Sources/CueCore"),
        .executableTarget(name: "CueCard", dependencies: ["CueCore"], path: "Sources/CueCard"),
        .executableTarget(name: "cuecard-verify", path: "Sources/cuecard-verify"),
        .testTarget(name: "CueCoreTests", dependencies: ["CueCore"], path: "Tests/CueCoreTests"),
    ]
)
