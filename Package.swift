// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "CallRecorder",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(
            name: "CallRecorder",
            path: "Sources/CallRecorder",
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("AppKit"),
                .linkedFramework("UserNotifications"),
                .linkedFramework("EventKit"),
            ]
        ),
        // `swift test`: the rules for what gets recorded and what gets asked about first.
        .testTarget(
            name: "CallRecorderTests",
            dependencies: ["CallRecorder"],
            path: "Tests/CallRecorderTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
