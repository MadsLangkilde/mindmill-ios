// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "MindWheelCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "MindWheelCore", targets: ["MindWheelCore"]),
    ],
    targets: [
        .target(name: "MindWheelCore"),
        .testTarget(name: "MindWheelCoreTests", dependencies: ["MindWheelCore"]),
    ],
    swiftLanguageModes: [.v5]
)
