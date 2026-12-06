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
        // Left out of every capture: GoldenNotch itself, and password managers and any other app on the
        // clipboard's ignore list, so a visible password never goes along with a question.
        let ignored = Set(Prefs.clipboardIgnoredApps)
        let hiddenWindows = content.windows.filter { window in
            if window.owningApplication?.processID == ownPID { return true }
            guard let bundle = window.owningApplication?.bundleIdentifier else { return false }
            return ignored.contains(bundle)
        }
        let filter = SCContentFilter(display: display, excludingWindows: hiddenWindows)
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


/// Screen Recording permission, asked for at most once each time GoldenNotch runs.
/// macOS only notices a newly granted permission after the app is reopened, so asking again
/// and again in the same run would just repeat the same dialog.
enum ScreenAccess {
    private static var asked = false

    static let howToAllow = "turn on GoldenNotch in System Settings, Privacy & Security, Screen & System Audio Recording, then quit and reopen GoldenNotch"

    /// True when the screen can be captured. Shows the macOS dialog only the first time it can't.
    static func allowed() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        if !asked {
            asked = true
            Log.warn("screen", "Screen Recording is not allowed; asking once")
            CGRequestScreenCaptureAccess()
        }
        return false
    }
}
