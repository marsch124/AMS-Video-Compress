// swift-tools-version: 5.9
// The rules of AMS Video Compress: which picture size and data rate each choice gives, what a copy will weigh,
// when a video is already small enough, the order of the queue, and the totals. No screens and no video here,
// so `swift test --package-path Core` runs anywhere in seconds.
import PackageDescription

let package = Package(
    name: "VideoCore",
    defaultLocalization: "en",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [.library(name: "VideoCore", targets: ["VideoCore", "VideoEngine"])],
    targets: [
        .target(name: "VideoCore"),
        // The part that reads and writes video (AVFoundation). Tested with a small clip the test draws itself.
        .target(name: "VideoEngine", dependencies: ["VideoCore"]),
        .testTarget(name: "VideoCoreTests", dependencies: ["VideoCore", "VideoEngine"]),
    ]
)
