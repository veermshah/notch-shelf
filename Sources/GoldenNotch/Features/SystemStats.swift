import Darwin
import Foundation
import IOKit
import Network

/// Live numbers about this Mac: processor, graphics, memory, network speed and heat.
/// Read from the system on this Mac only, and only while the System tab is open.
final class SystemStats: ObservableObject {
    struct Sample: Equatable {
        var cpu: Double = 0            // 0...1 across all cores
        var gpu: Double?               // 0...1, when the graphics driver reports it
        var memoryUsed: UInt64 = 0
        var memoryTotal: UInt64 = ProcessInfo.processInfo.physicalMemory
        var down: Double = 0           // bytes per second
        var up: Double = 0
        var thermal: ProcessInfo.ThermalState = .nominal
        var ping: Double?              // milliseconds to reach the internet, when it answers

        var memory: Double { memoryTotal > 0 ? Double(memoryUsed) / Double(memoryTotal) : 0 }
    }

    @Published private(set) var now = Sample()
    @Published private(set) var cpuHistory: [Double] = []
    @Published private(set) var gpuHistory: [Double] = []
    @Published private(set) var memoryHistory: [Double] = []
    @Published private(set) var downHistory: [Double] = []
    @Published private(set) var upHistory: [Double] = []

    private var timer: Timer?
    private var lastTicks: (busy: UInt64, total: UInt64)?
    private var lastNet: (down: UInt64, up: UInt64, at: Date)?
    private let queue = DispatchQueue(label: "GoldenNotch.systemstats", qos: .utility)
    private static let keep = 60
    static let interval: TimeInterval = 2

    func start() {
        guard timer == nil else { return }
        sample()
        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in self?.sample() }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        lastTicks = nil
        lastNet = nil
    }

    private var sampleCount = 0

    /// How long a connection to a well-known address (Cloudflare's 1.1.1.1) takes to open: about one
    /// round trip. Nothing is sent over it. Measured every few readings, only while the tab is open.
    static func measurePing(on queue: DispatchQueue, completion: @escaping (Double?) -> Void) {
        let connection = NWConnection(host: "1.1.1.1", port: 443, using: .tcp)
        let started = DispatchTime.now()
        var finished = false
        let finish: (Double?) -> Void = { value in
            guard !finished else { return }
            finished = true
            connection.cancel()
            completion(value)
        }
        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                finish(Double(DispatchTime.now().uptimeNanoseconds - started.uptimeNanoseconds) / 1_000_000)
            case .failed, .cancelled:
                finish(nil)
            default:
                break
            }
        }
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + 2) { finish(nil) }
    }

    private func sample() {
        if sampleCount % 3 == 0 {
            Self.measurePing(on: queue) { [weak self] value in
                DispatchQueue.main.async {
                    guard let self, self.timer != nil else { return }
                    self.now.ping = value
                }
            }
        }
        sampleCount += 1
        queue.async { [weak self] in
            guard let self else { return }
            let ticks = Self.cpuTicks()
            let net = Self.networkBytes()
            let memory = Self.memoryUsed()
            let gpu = Self.gpuUtilization()
            let at = Date()
            DispatchQueue.main.async {
                var next = self.now
                if let ticks, let last = self.lastTicks, ticks.total > last.total {
                    next.cpu = min(1, max(0, Double(ticks.busy &- last.busy) / Double(ticks.total &- last.total)))
                }
                self.lastTicks = ticks
                if let net, let last = self.lastNet {
                    let seconds = at.timeIntervalSince(last.at)
                    // A counter that went backwards (interface reset, wrap) skips one reading.
                    if seconds > 0.2, net.down >= last.down, net.up >= last.up {
                        next.down = Double(net.down - last.down) / seconds
                        next.up = Double(net.up - last.up) / seconds
                    }
                }
                if let net { self.lastNet = (net.down, net.up, at) }
                if let memory { next.memoryUsed = memory }
                next.gpu = gpu
                next.thermal = ProcessInfo.processInfo.thermalState
                self.now = next
                Self.push(&self.cpuHistory, next.cpu)
                Self.push(&self.memoryHistory, next.memory)
                Self.push(&self.downHistory, next.down)
                Self.push(&self.upHistory, next.up)
                if let gpu { Self.push(&self.gpuHistory, gpu) }
            }
        }
    }

    private static func push(_ list: inout [Double], _ value: Double) {
        list.append(value)
        if list.count > keep { list.removeFirst(list.count - keep) }
    }

    // MARK: Readers

    /// Busy and total processor time since boot, summed over every core.
    private static func cpuTicks() -> (busy: UInt64, total: UInt64)? {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount) == KERN_SUCCESS,
              let info else { return nil }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))
        }
        var busy: UInt64 = 0
        var total: UInt64 = 0
        for core in 0..<Int(count) {
            let base = core * Int(CPU_STATE_MAX)
            let user = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_USER)]))
            let system = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)]))
            let nice = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)]))
            let idle = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)]))
            busy += user + system + nice
            total += user + system + nice + idle
        }
        return (busy, total)
    }

    /// Memory in use the way Activity Monitor counts it: app memory, wired and compressed.
    private static func memoryUsed() -> UInt64? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let page = UInt64(vm_kernel_page_size)
        let pages = UInt64(stats.internal_page_count) &- UInt64(stats.purgeable_count)
            &+ UInt64(stats.wire_count) &+ UInt64(stats.compressor_page_count)
        return pages * page
    }

    /// Bytes received and sent on every real network interface since boot.
    private static func networkBytes() -> (down: UInt64, up: UInt64)? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return nil }
        defer { freeifaddrs(list) }
        var down: UInt64 = 0
        var up: UInt64 = 0
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = cursor {
            defer { cursor = entry.pointee.ifa_next }
            guard let address = entry.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_LINK),
                  let data = entry.pointee.ifa_data else { continue }
            let flags = Int32(entry.pointee.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0 else { continue }
            let name = String(cString: entry.pointee.ifa_name)
            // Wi-Fi, Ethernet and phone tethering; not VPN tunnels (their traffic is already counted underneath).
            guard name.hasPrefix("en") || name.hasPrefix("pdp_ip") else { continue }
            let stats = data.assumingMemoryBound(to: if_data.self).pointee
            down += UInt64(stats.ifi_ibytes)
            up += UInt64(stats.ifi_obytes)
        }
        return (down, up)
    }

    /// How busy the graphics chip is, when its driver says.
    private static func gpuUtilization() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var best: Double?
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            guard let stats = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any] else { continue }
            if let percent = (stats["Device Utilization %"] as? NSNumber)?.doubleValue {
                best = max(best ?? 0, min(1, max(0, percent / 100)))
            }
        }
        return best
    }

    // MARK: Words

    static func speed(_ bytesPerSecond: Double) -> String {
        let bits = bytesPerSecond
        if bits >= 1_000_000 { return String(format: "%.1f MB/s", bits / 1_000_000) }
        if bits >= 1_000 { return String(format: "%.0f KB/s", bits / 1_000) }
        return "0 KB/s"
    }

    static func gigabytes(_ bytes: UInt64) -> String {
        String(format: "%.1f GB", Double(bytes) / 1_073_741_824)
    }

    /// macOS only reports heat once it has started slowing the Mac down, so "nominal" doesn't mean
    /// cool to the touch. Until then the battery's own thermometer says how warm the case is.
    static func thermalWord(_ state: ProcessInfo.ThermalState, batteryCelsius: Double? = nil) -> String {
        switch state {
        case .nominal:
            guard let batteryCelsius else { return "Normal" }
            if batteryCelsius >= 41 { return "Hot" }
            if batteryCelsius >= 36 { return "Warm" }
            return batteryCelsius < 31 ? "Cool" : "Normal"
        case .fair: return "Warm"
        case .serious: return "Hot"
        case .critical: return "Very hot"
        @unknown default: return "Unknown"
        }
    }
}
