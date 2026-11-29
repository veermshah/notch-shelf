// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Brimstash",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "Brimstash",
            path: "Sources/Brimstash",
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
        )
    ]
)
