import AppKit
import AVFoundation
import SwiftUI

// MARK: Clipboard

struct ClipboardTab: View {
    @ObservedObject var clipboard: ClipboardHistory
    @AppStorage(Prefs.Key.clipboardEnabled) private var enabled = false
    @State private var copiedID: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                CardTitle(text: "Clipboard History")
                Spacer()
                if enabled && !clipboard.entries.isEmpty {
                    Button("Clear") { clipboard.clear() }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.6))
                }
            }
            if !enabled {
                HintText(text: "Keep the last 25 things you copy, so you can copy them again with one click. Kept in memory only and cleared when you quit. Password manager items are skipped.")
                Button("Turn On") { enabled = true }
                    .buttonStyle(PillButtonStyle())
            } else if clipboard.entries.isEmpty {
                HintText(text: "Copy some text and it shows up here.")
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(clipboard.entries) { entry in
                            Button {
                                clipboard.copy(entry)
                                copiedID = entry.id
                            } label: {
                                HStack(spacing: 8) {
                                    Text(entry.preview)
                                        .font(.system(size: 12))
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                    Spacer(minLength: 8)
                                    Text(copiedID == entry.id ? "Copied" : (entry.sourceApp ?? ""))
                                        .font(.system(size: 10))
                                        .foregroundStyle(Color.white.opacity(0.45))
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06)))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }
}

// MARK: Timer

struct TimerTab: View {
    @ObservedObject var timer: TimerService

    private let presets: [Int] = [1, 3, 5, 10, 15, 25, 45, 60]

    var body: some View {
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 8) {
                CardTitle(text: "Timer")
                Text(timer.isRunning ? timer.displayText : "Ready")
                    .font(.system(size: 36, weight: .semibold, design: .rounded).monospacedDigit())
                if timer.isRunning {
                    HStack(spacing: 6) {
                        Button(timer.isPaused ? "Resume" : "Pause") { timer.togglePause() }
                            .buttonStyle(PillButtonStyle(prominent: true))
                        Button("+1 min") { timer.addMinute() }
                            .buttonStyle(PillButtonStyle())
                        Button("Cancel") { timer.cancel() }
                            .buttonStyle(PillButtonStyle())
                    }
                } else {
                    HintText(text: "Pick a length. It counts down beside the notch and chimes when it's done.")
                }
            }
            .frame(width: 260, alignment: .leading)

            LazyVGrid(columns: Array(repeating: GridItem(.fixed(64), spacing: 8), count: 4), spacing: 8) {
                ForEach(presets, id: \.self) { minutes in
                    Button("\(minutes) min") { timer.start(minutes: Double(minutes)) }
                        .buttonStyle(PillButtonStyle())
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: Mirror

struct MirrorTab: View {
    @State private var status = AVCaptureDevice.authorizationStatus(for: .video)

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                CardTitle(text: "Mirror")
                HintText(text: "A quick look at your camera before a call. The camera turns off as soon as you leave this tab. Nothing is recorded.")
                if status == .notDetermined {
                    Button("Turn On Camera") {
                        AVCaptureDevice.requestAccess(for: .video) { _ in
                            Task { @MainActor in
                                status = AVCaptureDevice.authorizationStatus(for: .video)
                            }
                        }
                    }
                    .buttonStyle(PillButtonStyle())
                } else if status != .authorized {
                    HintText(text: "Camera access is off. Allow it in System Settings, Privacy & Security, Camera.")
                }
            }
            .frame(width: 220, alignment: .leading)

            Group {
                if status == .authorized {
                    CameraPreview()
                } else {
                    Color.white.opacity(0.06)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
    }
}

private struct CameraPreview: NSViewRepresentable {
    func makeNSView(context: Context) -> CameraPreviewView {
        let view = CameraPreviewView()
        view.startSession()
        return view
    }

    func updateNSView(_ nsView: CameraPreviewView, context: Context) {}

    static func dismantleNSView(_ nsView: CameraPreviewView, coordinator: ()) {
        nsView.stopSession()
    }
}

final class CameraPreviewView: NSView {
    private let session = AVCaptureSession()
    private let previewLayer: AVCaptureVideoPreviewLayer
    private let sessionQueue = DispatchQueue(label: "notchshelf.camera")

    override init(frame frameRect: NSRect) {
        previewLayer = AVCaptureVideoPreviewLayer(session: session)
        super.init(frame: frameRect)
        layer = CALayer()
        wantsLayer = true
        previewLayer.videoGravity = .resizeAspectFill
        layer?.addSublayer(previewLayer)

        session.sessionPreset = .medium
        if let device = AVCaptureDevice.default(for: .video),
           let input = try? AVCaptureDeviceInput(device: device),
           session.canAddInput(input) {
            session.addInput(input)
        }
        if let connection = previewLayer.connection, connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
    }

    convenience init() {
        self.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func layout() {
        super.layout()
        previewLayer.frame = bounds
    }

    func startSession() {
        let session = self.session
        sessionQueue.async {
            if !session.isRunning { session.startRunning() }
        }
    }

    func stopSession() {
        let session = self.session
        sessionQueue.async {
            if session.isRunning { session.stopRunning() }
        }
    }
}
