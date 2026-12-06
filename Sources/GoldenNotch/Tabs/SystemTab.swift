import SwiftUI

/// The System tab: processor, graphics, memory, network and heat at a glance, each with the last two minutes.
struct SystemTab: View {
    @ObservedObject var stats: SystemStats
    @ObservedObject var battery: BatteryMonitor

    var body: some View {
        HStack(spacing: 8) {
            StatTile(title: "Processor", symbol: "cpu", value: percent(stats.now.cpu), detail: "\(ProcessInfo.processInfo.activeProcessorCount) cores",
                     history: stats.cpuHistory, ceiling: 1, tint: tint(stats.now.cpu))
            if let gpu = stats.now.gpu {
                StatTile(title: "Graphics", symbol: "square.stack.3d.up", value: percent(gpu), detail: "GPU",
                         history: stats.gpuHistory, ceiling: 1, tint: tint(gpu))
            }
            StatTile(title: "Memory", symbol: "memorychip", value: percent(stats.now.memory),
                     detail: "\(SystemStats.gigabytes(stats.now.memoryUsed)) of \(SystemStats.gigabytes(stats.now.memoryTotal))",
                     history: stats.memoryHistory, ceiling: 1, tint: tint(stats.now.memory))
            StatTile(title: "Network", symbol: "arrow.up.arrow.down", value: "↓ " + SystemStats.speed(stats.now.down),
                     detail: "↑ " + SystemStats.speed(stats.now.up) + (stats.now.ping.map { String(format: " · %.0f ms", $0) } ?? ""),
                     history: stats.downHistory, ceiling: nil, tint: ActivityTint.info.color())
            StatTile(title: "Heat", symbol: "thermometer.medium", value: SystemStats.thermalWord(stats.now.thermal),
                     detail: heatDetail, history: [], ceiling: nil, tint: heatTint)
        }
        .onAppear { if !SnapshotMode.isActive { stats.start() } }
        .onDisappear { stats.stop() }
    }

    private var heatDetail: String {
        var parts: [String] = []
        if let celsius = battery.state.temperatureCelsius { parts.append(String(format: "Battery %.0f°C", celsius)) }
        if battery.state.hasBattery { parts.append("\(battery.state.percent)%") }
        return parts.isEmpty ? "macOS's own reading" : parts.joined(separator: " · ")
    }

    private var heatTint: Color {
        switch stats.now.thermal {
        case .nominal: return ActivityTint.good.color()
        case .fair: return ActivityTint.yellow.color()
        default: return ActivityTint.needsYou.color()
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
