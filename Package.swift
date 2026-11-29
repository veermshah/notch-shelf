// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "NotchShelf",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "NotchShelf",
            path: "Sources/NotchShelf",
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
            ]
        )
    ]
)
