import Foundation

/// A local Unix socket that Claude Code's hooks talk to. Nothing here touches the network:
/// the socket is a file in GoldenNotch's Application Support folder, readable only by you.
final class AgentBridge: @unchecked Sendable {
    typealias Handler = ([String: Any], @escaping (Data?) -> Void) -> Void

    static var socketURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("GoldenNotch", isDirectory: true).appendingPathComponent("agents.sock")
    }

    /// Called on the main thread with each message and a reply function (call it once, with nil for "no answer").
    var handler: Handler?

    private var listenFD: Int32 = -1
    private var source: DispatchSourceRead?
    private let queue = DispatchQueue(label: "brimstash.agents.accept")

    var isRunning: Bool { source != nil }

    func start() {
        guard source == nil else { return }
        let url = Self.socketURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let path = url.path
        unlink(path)

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else {
            close(fd)
            return
        }
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            raw.copyBytes(from: bytes)
        }
        let length = socklen_t(MemoryLayout<sockaddr_un>.size)
        let bound = withUnsafePointer(to: &addr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, length) }
        }
        guard bound == 0, listen(fd, 16) == 0 else {
            close(fd)
            return
        }
        chmod(path, 0o600)
        listenFD = fd

        let readSource = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        readSource.setEventHandler { [weak self] in self?.acceptOne() }
        readSource.setCancelHandler {
            close(fd)
            unlink(path)
        }
        readSource.resume()
        source = readSource
    }

    func stop() {
        source?.cancel()
        source = nil
        listenFD = -1
    }

    private func acceptOne() {
        let client = accept(listenFD, nil, nil)
        guard client >= 0 else { return }
        // Only this user's own processes may talk to the app (the socket file is already private to you).
        var uid: uid_t = 0
        var gid: gid_t = 0
        guard getpeereid(client, &uid, &gid) == 0, uid == getuid() else {
            close(client)
            return
        }
        var one: Int32 = 1
        setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        var wait = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let data = Self.readAll(client, limit: 2_000_000)
            guard let message = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                close(client)
                return
            }
            let once = ReplyOnce(fd: client)
            DispatchQueue.main.async {
                if let handler = self?.handler {
                    handler(message) { once.send($0) }
                } else {
                    once.send(nil)
                }
            }
        }
    }

    static func readAll(_ fd: Int32, limit: Int) -> Data {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 16_384)
        while data.count < limit {
            let count = read(fd, &buffer, buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }
}

/// Writes the answer and closes the connection exactly once.
private final class ReplyOnce: @unchecked Sendable {
    private let fd: Int32
    private var done = false
    private let lock = NSLock()

    init(fd: Int32) { self.fd = fd }

    func send(_ data: Data?) {
        lock.lock()
        defer { lock.unlock() }
        guard !done else { return }
        done = true
        if let data, !data.isEmpty {
            var sent = 0
            data.withUnsafeBytes { raw in
                while sent < raw.count {
                    let written = write(fd, raw.baseAddress! + sent, raw.count - sent)
                    if written <= 0 { break }
                    sent += written
                }
            }
            // The hook command had already gone (it gave up waiting, or Claude Code stopped it).
            if sent < data.count { Log.warn("agents", "The answer couldn't be delivered: the hook had stopped waiting (\(sent) of \(data.count) bytes)") }
        }
        close(fd)
    }
}

/// The small command Claude Code runs for each hook: `GoldenNotch --agent-hook <Event>`.
/// It forwards the hook's input to the running app over the socket and prints the app's answer, if any.
/// If GoldenNotch isn't running or doesn't answer in time, it prints nothing, so Claude Code carries on as usual
/// (for a permission request, that means its normal prompt in the terminal).
enum AgentHook {
    static func run(event: String) -> Never {
        let input = FileHandle.standardInput.readDataToEndOfFile()
        var message = ((try? JSONSerialization.jsonObject(with: input)) as? [String: Any]) ?? [:]
        message["brimstash_event"] = event
        let environment = ProcessInfo.processInfo.environment
        // The terminal app that launched Claude Code, so a click in the notch can bring it forward.
        if let terminal = environment["__CFBundleIdentifier"] ?? environment["TERM_PROGRAM"] {
            message["brimstash_terminal"] = terminal
        }
        guard let payload = try? JSONSerialization.data(withJSONObject: message) else { exit(0) }

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { exit(0) }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(AgentBridge.socketURL.path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { exit(0) }
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in raw.copyBytes(from: bytes) }
        let connected = withUnsafePointer(to: &addr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connected == 0 else { exit(0) }

        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        payload.withUnsafeBytes { raw in
            var offset = 0
            while offset < raw.count {
                let written = write(fd, raw.baseAddress! + offset, raw.count - offset)
                if written <= 0 { break }
                offset += written
            }
        }
        shutdown(fd, SHUT_WR)

        // Permission requests wait for you; everything else only waits a moment.
        var wait = timeval(tv_sec: event == "PermissionRequest" ? 115 : 3, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        let answer = AgentBridge.readAll(fd, limit: 200_000)
        close(fd)
        if !answer.isEmpty {
            FileHandle.standardOutput.write(answer)
        }
        exit(0)
    }
}
