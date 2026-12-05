// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Backtick",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "BacktickCore"),
        .executableTarget(name: "Backtick", dependencies: ["BacktickCore"]),
        .executableTarget(name: "BacktickChecks", dependencies: ["BacktickCore"]),
    ]
)
