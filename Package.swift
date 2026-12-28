// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "VivoPods",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "VivoPodsKit", targets: ["VivoPodsKit"]),
    ],
    targets: [
        .target(name: "VivoPodsKit", path: "Sources/VivoPodsKit"),
        .testTarget(name: "VivoPodsKitTests", dependencies: ["VivoPodsKit"], path: "Tests/VivoPodsKitTests"),
    ]
)
