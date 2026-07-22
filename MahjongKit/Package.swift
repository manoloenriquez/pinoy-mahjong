// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MahjongKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "MahjongCore", targets: ["MahjongCore"]),
        .library(name: "MahjongAI", targets: ["MahjongAI"]),
        .library(name: "MahjongNet", targets: ["MahjongNet"]),
    ],
    targets: [
        .target(name: "MahjongCore"),
        .target(name: "MahjongAI", dependencies: ["MahjongCore"]),
        .target(name: "MahjongNet", dependencies: ["MahjongCore"]),
        .testTarget(name: "MahjongCoreTests", dependencies: ["MahjongCore"]),
        .testTarget(name: "MahjongAITests", dependencies: ["MahjongAI", "MahjongCore"]),
        .testTarget(name: "MahjongNetTests", dependencies: ["MahjongNet", "MahjongCore"]),
    ]
)
