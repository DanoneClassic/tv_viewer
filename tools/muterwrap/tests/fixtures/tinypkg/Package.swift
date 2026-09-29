// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Tiny",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "Tiny"),
        .testTarget(name: "TinyTests", dependencies: ["Tiny"]),
    ]
)
