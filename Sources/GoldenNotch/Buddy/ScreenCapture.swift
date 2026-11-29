import CoreGraphics
import Foundation
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

/// One screenshot of the display under the pointer, taken only when you ask Buddy something.
/// GoldenNotch's own windows are left out of the picture.
enum ScreenCapture {
    enum CaptureError: Error {
        case noDisplay
    }

    @available(macOS 14.0, *)
    static func capture(displayID: CGDirectDisplayID, size: CGSize, sourceRect: CGRect? = nil) async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == displayID }) ?? content.displays.first else {
            throw CaptureError.noDisplay
        }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownWindows = content.windows.filter { $0.owningApplication?.processID == ownPID }
        let filter = SCContentFilter(display: display, excludingWindows: ownWindows)
        let config = SCStreamConfiguration()
        config.width = Int(size.width)
        config.height = Int(size.height)
        config.showsCursor = sourceRect == nil
        if let sourceRect {
            // A part of the display, in points from its top left corner.
            let bounds = CGRect(x: 0, y: 0, width: CGFloat(display.width), height: CGFloat(display.height))
            let clipped = sourceRect.intersection(bounds)
            if !clipped.isNull, clipped.width > 1, clipped.height > 1 {
                config.sourceRect = clipped
            }
        }
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    static func jpegData(_ image: CGImage, quality: Double = 0.75) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        let options = [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary
        CGImageDestinationAddImage(destination, image, options)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}
