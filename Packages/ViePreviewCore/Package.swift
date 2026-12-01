// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ViePreviewCore",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "ViePreviewCore", targets: ["ViePreviewCore"]),
    ],
    targets: [
        .target(name: "ViePreviewCore"),
        .testTarget(name: "ViePreviewCoreTests", dependencies: ["ViePreviewCore"]),
    ]
)
