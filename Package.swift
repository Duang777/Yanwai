// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "YanwaiCore",
    platforms: [.macOS(.v13), .iOS("18.0")],
    targets: [
        .target(name: "YanwaiCore", path: "Core"),
        .testTarget(name: "CoreTests", dependencies: ["YanwaiCore"], path: "Tests")
    ]
)
