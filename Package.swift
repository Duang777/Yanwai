// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "YanwaiCore",
    platforms: [.macOS(.v14), .iOS("18.0")],
    targets: [
        .target(name: "YanwaiCore", path: "Core"),
        .testTarget(name: "CoreTests", dependencies: ["YanwaiCore"], path: "Tests")
    ]
)
