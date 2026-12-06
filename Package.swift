// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "GoldenNotch",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.4"),
    ],
    targets: [
        .executableTarget(
            name: "GoldenNotch",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/GoldenNotch",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreLocation"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("Carbon"),
                .linkedFramework("EventKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Speech"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("Security"),
                .linkedFramework("IOBluetooth"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("CoreImage"),
                .linkedFramework("ApplicationServices"),
            ]
        ),
        .testTarget(
            name: "GoldenNotchTests",
            dependencies: ["GoldenNotch"],
            path: "Tests/GoldenNotchTests"
        ),
    ]
)
