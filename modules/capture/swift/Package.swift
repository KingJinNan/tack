// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Capture",
    platforms: [.macOS(.v14)],
    products: [.library(name: "Capture", type: .dynamic, targets: ["Capture"])],
    targets: [
        .target(name: "Capture"),
        .testTarget(name: "CaptureTests", dependencies: ["Capture"])
    ],
    swiftLanguageModes: [.v5]
)
