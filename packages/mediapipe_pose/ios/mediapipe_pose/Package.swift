// swift-tools-version: 5.9
import PackageDescription

// iOS side of mediapipe_pose. Google ships MediaPipe Tasks for iOS through
// Swift Package Manager only, so this plugin needs Flutter's SwiftPM support
// (see the README). Pinned to the same release as Android's tasks-vision.
let package = Package(
    name: "mediapipe_pose",
    platforms: [
        .iOS("15.0")
    ],
    products: [
        .library(name: "mediapipe-pose", targets: ["mediapipe_pose"])
    ],
    dependencies: [
        .package(url: "https://github.com/google-ai-edge/mediapipe", exact: "1.2.3")
    ],
    targets: [
        .target(
            name: "mediapipe_pose",
            dependencies: [
                .product(name: "MediaPipeTasksVision", package: "mediapipe")
            ]
        )
    ]
)
