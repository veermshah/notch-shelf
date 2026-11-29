import AppKit
import AVFoundation
import SwiftUI

// MARK: Notes

/// Quick notes, saved as plain text on this Mac as you type.
struct NotesTab: View {
    @ObservedObject var notes: NotesStore
    @ObservedObject var model: NotchViewModel
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                CardTitle(text: "Notes", symbol: "note.text")
                Spacer()
                Text("\(notes.text.count) characters")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Theme.tertiary)
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(notes.text, forType: .string)
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .buttonStyle(CircleIconButtonStyle(size: 22))
                .help("Copy all")
            }
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .fill(Theme.cardFill)
                if notes.text.isEmpty && !focused {
                    Text("Jot something down. It stays on your Mac.")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.tertiary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $notes.text)
                    .font(.system(size: 13))
                    .lineSpacing(3)
                    .scrollContentBackground(.hidden)
                    .scrollIndicators(.never)
                    .focused($focused)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)
            }
        }
        .onChange(of: focused) { value in model.isTyping = value }
        .onDisappear { model.isTyping = false }
    }
}

// MARK: Clipboard

struct ClipboardTab: View {
    @ObservedObject var clipboard: ClipboardHistory
    @ObservedObject var model: NotchViewModel
    @AppStorage(Prefs.Key.clipboardEnabled) private var enabled = false
    @State private var copiedID: UUID?
    @State private var query = ""
    @FocusState private var searching: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 10) {
                CardTitle(text: "Clipboard", symbol: "doc.on.clipboard.fill")
                if enabled && !clipboard.entries.isEmpty {
                    HStack(spacing: 5) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Theme.tertiary)
                        TextField("Search", text: $query)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .focused($searching)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.white.opacity(0.08)))
                    .frame(maxWidth: 220)
                }
                Spacer()
                if enabled && !clipboard.entries.isEmpty {
                    Button("Clear") { clipboard.clear() }
                        .buttonStyle(PillButtonStyle())
                }
            }
            if !enabled {
                HintText(text: "Keeps the last \(ClipboardHistory.limit) things you copy so you can copy them again with one click. In memory only, cleared when you quit, and items that password managers mark as private are skipped.")
                Button("Turn On") { enabled = true }
                    .buttonStyle(PillButtonStyle(prominent: true))
            } else if clipboard.entries.isEmpty {
                HintText(text: "Copy some text and it shows up here.")
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(filtered) { entry in
                            Button {
                                clipboard.copy(entry)
                                copiedID = entry.id
                            } label: {
                                HStack(spacing: 8) {
                                    Text(entry.preview)
                                        .font(.system(size: 12.5))
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                    Spacer(minLength: 8)
                                    Text(copiedID == entry.id ? "Copied" : (entry.sourceApp ?? ""))
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(copiedID == entry.id ? ActivityTint.green.color() : Theme.tertiary)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.06)))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.bottom, 18)
                }
                .mask(
                    VStack(spacing: 0) {
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                            .frame(height: 22)
                    }
                )
            }
        }
        .onChange(of: searching) { value in model.isTyping = value }
        .onDisappear { model.isTyping = false }
    }

    private var filtered: [ClipboardHistory.Entry] {
        let needle = query.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return clipboard.entries }
        return clipboard.entries.filter { $0.text.localizedCaseInsensitiveContains(needle) }
    }
}

// MARK: Timer and eye breaks

struct TimerTab: View {
    @ObservedObject var timer: TimerService
    @ObservedObject var eyeBreak: EyeBreakService
    @AppStorage(Prefs.Key.eyeBreaks) private var eyeBreaks = false

    private let presets: [Int] = [1, 3, 5, 10, 15, 25, 45, 60]

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            NotchCard {
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        CardTitle(text: "Timer", symbol: "timer")
                        ZStack {
                            Circle().stroke(Color.white.opacity(0.14), lineWidth: 6)
                            Circle()
                                .trim(from: 0, to: progress)
                                .stroke(ActivityTint.orange.color(), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                                .animation(.linear(duration: 1), value: progress)
                            Text(timer.isRunning ? timer.displayText : "0:00")
                                .font(.system(size: 20, weight: .semibold, design: .rounded).monospacedDigit())
                                .contentTransition(.numericText(countsDown: true))
                        }
                        .frame(width: 96, height: 96)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        if timer.isRunning {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(timer.isPaused ? "Paused" : "Ends at \(TimeText.shortTime(Date().addingTimeInterval(timer.remaining)))")
                                    .font(.system(size: 15, weight: .semibold))
                                Text("\(Int((timer.total / 60).rounded())) minute timer")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(Theme.secondary)
                            }
                            Spacer(minLength: 0)
                            HStack(spacing: 6) {
                                Button(timer.isPaused ? "Resume" : "Pause") { timer.togglePause() }
                                    .buttonStyle(PillButtonStyle(prominent: true, tint: ActivityTint.orange.color(), width: 72))
                                Button("+1 min") { timer.addMinute() }
                                    .buttonStyle(PillButtonStyle(width: 72))
                                Button("Cancel") { timer.cancel() }
                                    .buttonStyle(PillButtonStyle(width: 72))
                            }
                        } else {
                            LazyVGrid(columns: Array(repeating: GridItem(.fixed(58), spacing: 6), count: 4), spacing: 6) {
                                ForEach(presets, id: \.self) { minutes in
                                    Button("\(minutes)m") { timer.start(minutes: Double(minutes)) }
                                        .buttonStyle(PillButtonStyle())
                                }
                            }
                            Text("Counts down beside the notch and chimes when it's done.")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Theme.tertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.top, 20)
                    .frame(maxHeight: .infinity, alignment: .topLeading)
                }
            }
            .frame(width: 410)

            NotchCard {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        CardTitle(text: "Eye Breaks", symbol: "eye.fill")
                        Spacer()
                        Toggle("", isOn: $eyeBreaks)
                            .toggleStyle(NotchSwitchStyle())
                            .labelsHidden()
                    }
                    Text("20-20-20")
                        .font(.system(size: 22, weight: .semibold, design: .rounded))
                    Text("Every 20 minutes at your Mac, look at something 20 feet away for 20 seconds.")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if eyeBreaks {
                        HStack {
                            if eyeBreak.isOnBreak {
                                Text("Break: \(eyeBreak.breakSecondsLeft)s")
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                                Spacer()
                                Button("Skip") { eyeBreak.skipBreak() }
                                    .buttonStyle(PillButtonStyle())
                            } else {
                                if let next = eyeBreak.nextBreak {
                                    Text("Next in \(max(Int(next.timeIntervalSinceNow / 60), 0)) min")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(Theme.secondary)
                                }
                                Spacer()
                                Button("Break Now") { eyeBreak.startBreakNow() }
                                    .buttonStyle(PillButtonStyle())
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var progress: CGFloat {
        guard timer.isRunning, timer.total > 0 else { return 0 }
        return CGFloat(timer.remaining / timer.total)
    }
}

// MARK: Mirror

struct MirrorTab: View {
    @State private var status = AVCaptureDevice.authorizationStatus(for: .video)

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                CardTitle(text: "Mirror", symbol: "camera.fill")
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
            .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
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
    private let sessionQueue = DispatchQueue(label: "brimstash.camera")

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
