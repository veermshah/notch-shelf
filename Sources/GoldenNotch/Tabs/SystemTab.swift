import SwiftUI

/// The System tab: processor, graphics, memory, network and heat at a glance, each with the last two minutes.
struct SystemTab: View {
    @ObservedObject var stats: SystemStats
    @ObservedObject var battery: BatteryMonitor

    @State private var showingMemory = false

    var body: some View {
        ZStack {
            if showingMemory {
                MemoryDetail(stats: stats) { withAnimation(Motion.spring(response: 0.32, dampingFraction: 0.86)) { showingMemory = false } }
                    .transition(.opacity.combined(with: .offset(y: 6)))
            } else {
                tiles.transition(.opacity)
            }
        }
        .onAppear { if !SnapshotMode.isActive { stats.start() } }
        .onDisappear { stats.stop() }
    }

    private var tiles: some View {
        HStack(spacing: 8) {
            StatTile(title: "Processor", symbol: "cpu", value: percent(stats.now.cpu), detail: "\(ProcessInfo.processInfo.activeProcessorCount) cores",
                     history: stats.cpuHistory, ceiling: 1, tint: tint(stats.now.cpu))
            if let gpu = stats.now.gpu {
                StatTile(title: "Graphics", symbol: "square.stack.3d.up", value: percent(gpu), detail: "GPU",
                         history: stats.gpuHistory, ceiling: 1, tint: tint(gpu))
            }
            // Pressure is the real health check: "used" memory is mostly macOS keeping things handy.
            StatTile(title: "Memory", symbol: "memorychip", value: MemoryUsage.pressure.word,
                     detail: "\(percent(stats.now.memory)) used · \(SystemStats.gigabytes(MemoryUsage.swapUsed)) swap",
                     history: stats.memoryHistory, ceiling: 1, tint: pressureTint(MemoryUsage.pressure))
                .overlay(alignment: .topTrailing) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Theme.secondary)
                        .padding(11)
                }
                .contentShape(Rectangle())
                .onTapGesture { withAnimation(Motion.spring(response: 0.32, dampingFraction: 0.86)) { showingMemory = true } }
                .help("See which apps hold the most memory, and quit the heavy ones")
            StatTile(title: "Network", symbol: "arrow.up.arrow.down", value: "↓ " + SystemStats.speed(stats.now.down),
                     detail: "↑ " + SystemStats.speed(stats.now.up) + (stats.now.ping.map { String(format: " · %.0f ms", $0) } ?? ""),
                     history: stats.downHistory, ceiling: nil, tint: ActivityTint.info.color())
            StatTile(title: "Heat", symbol: "thermometer.medium", value: SystemStats.thermalWord(stats.now.thermal, batteryCelsius: battery.state.temperatureCelsius),
                     detail: heatDetail, history: [], ceiling: nil, tint: heatTint)
        }
    }

    private var heatDetail: String {
        var parts: [String] = []
        if let celsius = battery.state.temperatureCelsius { parts.append(String(format: "Battery %.0f°C", celsius)) }
        if battery.state.hasBattery { parts.append("\(battery.state.percent)%") }
        return parts.isEmpty ? "macOS's own reading" : parts.joined(separator: " · ")
    }

    private var heatTint: Color {
        switch stats.now.thermal {
        case .nominal:
            switch SystemStats.thermalWord(.nominal, batteryCelsius: battery.state.temperatureCelsius) {
            case "Hot": return ActivityTint.needsYou.color()
            case "Warm": return ActivityTint.yellow.color()
            default: return ActivityTint.good.color()
            }
        case .fair: return ActivityTint.yellow.color()
        default: return ActivityTint.needsYou.color()
        }
    }

    private func pressureTint(_ pressure: MemoryUsage.Pressure) -> Color {
        switch pressure {
        case .normal: return ActivityTint.info.color()
        case .warning: return ActivityTint.yellow.color()
        case .critical: return ActivityTint.needsYou.color()
        }
    }

    private func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }

    /// Calm until it matters: white, then yellow past 75%, red past 90%.
    private func tint(_ value: Double) -> Color {
        value >= 0.9 ? ActivityTint.needsYou.color() : value >= 0.75 ? ActivityTint.yellow.color() : ActivityTint.info.color()
    }
}

private struct StatTile: View {
    let title: String
    let symbol: String
    let value: String
    let detail: String
    let history: [Double]
    /// The top of the graph; nil scales to the highest recent value (network speed).
    let ceiling: Double?
    let tint: Color

    var body: some View {
        NotchCard(padding: 10) {
            VStack(alignment: .leading, spacing: 2) {
                CardTitle(text: title, symbol: symbol)
                Text(value)
                    .font(.system(size: 19, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .contentTransition(.numericText())
                    .animation(.easeOut(duration: 0.25), value: value)
                Text(detail)
                    .font(.system(size: 10.5).monospacedDigit())
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 2)
                Sparkline(values: history, ceiling: ceiling, tint: tint)
                    .frame(height: 30)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title): \(value), \(detail)")
    }
}

/// A small filled line graph of recent readings.
private struct Sparkline: View {
    let values: [Double]
    let ceiling: Double?
    let tint: Color

    var body: some View {
        GeometryReader { proxy in
            let top = max(ceiling ?? (values.max() ?? 0) * 1.15, 0.0001)
            let points = values.enumerated().map { index, value -> CGPoint in
                let x = values.count > 1 ? proxy.size.width * CGFloat(index) / CGFloat(values.count - 1) : proxy.size.width
                let y = proxy.size.height * (1 - CGFloat(min(value / top, 1)))
                return CGPoint(x: x, y: min(y, proxy.size.height - 1))
            }
            if points.count > 1 {
                Path { path in
                    path.move(to: CGPoint(x: points[0].x, y: proxy.size.height))
                    points.forEach { path.addLine(to: $0) }
                    path.addLine(to: CGPoint(x: points[points.count - 1].x, y: proxy.size.height))
                    path.closeSubpath()
                }
                .fill(LinearGradient(colors: [tint.opacity(0.32), tint.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                Path { path in
                    path.move(to: points[0])
                    points.dropFirst().forEach { path.addLine(to: $0) }
                }
                .stroke(tint.opacity(0.9), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
        }
        .animation(.linear(duration: 0.3), value: values)
        .accessibilityHidden(true)
    }
}

/// Memory at a closer look: how tight it is, and the heaviest apps with a button to quit each.
private struct MemoryDetail: View {
    @ObservedObject var stats: SystemStats
    var back: () -> Void
    @State private var apps: [MemoryUsage.AppUse] = []
    @State private var loaded = false
    @State private var quitting: Set<pid_t> = []
    @State private var swap: UInt64 = 0
    @State private var pressure = MemoryUsage.Pressure.normal

    var body: some View {
        NotchCard(padding: 10) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Button(action: back) {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left").font(.system(size: 9.5, weight: .bold))
                            Text("System").font(.system(size: 11.5, weight: .semibold))
                        }
                        .padding(.horizontal, 8)
                        .frame(height: 22)
                        .background(Capsule().fill(Color.white.opacity(0.1)))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    Text("Pressure: \(pressure.word)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(pressure == .normal ? Color.white : ActivityTint.yellow.color())
                    Text(pressure.meaning)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(SystemStats.gigabytes(stats.now.memoryUsed)) of \(SystemStats.gigabytes(stats.now.memoryTotal)) used · \(SystemStats.gigabytes(swap)) swap")
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(Theme.tertiary)
                    Spacer(minLength: 0)
                    Text("Quitting an app is what frees memory")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.tertiary)
                        .lineLimit(1)
                }
                if apps.isEmpty {
                    Text(loaded ? "No other apps are open." : "Looking…")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 5) {
                        ForEach(apps) { app in row(app) }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .onAppear(perform: refresh)
    }

    private func row(_ app: MemoryUsage.AppUse) -> some View {
        HStack(spacing: 8) {
            Group {
                if let icon = NSRunningApplication(processIdentifier: app.id)?.icon {
                    Image(nsImage: icon).resizable()
                } else {
                    Image(systemName: "app.fill").resizable().foregroundStyle(Theme.secondary)
                }
            }
            .frame(width: 20, height: 20)
            Text(app.name)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(SystemStats.gigabytes(app.bytes))
                .font(.system(size: 11.5).monospacedDigit())
                .foregroundStyle(Theme.secondary)
            Button(quitting.contains(app.id) ? "Quitting…" : "Quit") {
                quitting.insert(app.id)
                MemoryUsage.quit(app)
                // Give it a moment to close (or to ask about unsaved work), then look again.
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { refresh() }
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 9)
            .frame(height: 20)
            .background(Capsule().fill(Color.white.opacity(0.12)))
            .disabled(quitting.contains(app.id))
            .help("Quit \(app.name). It can still ask you to save your work.")
        }
        .padding(.horizontal, 8)
        .frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.05)))
    }

    private func refresh() {
        swap = MemoryUsage.swapUsed
        pressure = MemoryUsage.pressure
        MemoryUsage.topApps(limit: 6) { found in
            withAnimation(.easeOut(duration: 0.2)) {
                apps = found
                loaded = true
                quitting = []
            }
        }
    }
}
