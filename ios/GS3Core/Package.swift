// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "GS3Core",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "GS3Core", targets: ["GS3Core"]),
    ],
    targets: [
        .target(name: "GS3Core"),
        .testTarget(name: "GS3CoreTests", dependencies: ["GS3Core"]),
    ]
)
