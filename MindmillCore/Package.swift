// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "MindmillCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "MindmillCore", targets: ["MindmillCore"]),
    ],
    targets: [
        .target(name: "MindmillCore"),
        .testTarget(name: "MindmillCoreTests", dependencies: ["MindmillCore"]),
    ],
    swiftLanguageModes: [.v5]
)
