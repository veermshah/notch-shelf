import AppKit
import SwiftUI

struct HomeTab: View {
    let services: NotchServices
    var isDropTargeted: Bool
    var openSettings: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            WeatherCard(weather: services.weather, openSettings: openSettings)
                .frame(width: 150, alignment: .leading)
            SectionDivider()
            BatteryCard(battery: services.battery)
                .frame(width: 130, alignment: .leading)
            SectionDivider()
            ShelfView(shelf: services.shelf, isDropTargeted: isDropTargeted)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: Weather

struct WeatherCard: View {
    @ObservedObject var weather: WeatherService
    var openSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            CardTitle(text: "Weather")
            if let now = weather.current {
                HStack(spacing: 8) {
                    Image(systemName: WeatherCode.symbol(now.code, isDay: now.isDay))
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: 24))
                    Text("\(Int(now.temperature.rounded()))°")
                        .font(.system(size: 30, weight: .semibold, design: .rounded))
                }
                Text(WeatherCode.description(now.code))
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                HStack(spacing: 8) {
                    if let high = now.high { Text("H \(Int(high.rounded()))°") }
                    if let low = now.low { Text("L \(Int(low.rounded()))°") }
                }
                .font(.system(size: 11))
                .foregroundStyle(Color.white.opacity(0.65))
                Text(now.place)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.white.opacity(0.45))
                    .lineLimit(1)
                    .truncationMode(.tail)
            } else {
                HintText(text: weather.message ?? "No weather yet")
                Button("Open Settings", action: openSettings)
                    .buttonStyle(PillButtonStyle())
            }
        }
    }
}

// MARK: Battery

struct BatteryCard: View {
    @ObservedObject var battery: BatteryMonitor

    var body: some View {
        let state = battery.state
        VStack(alignment: .leading, spacing: 6) {
            CardTitle(text: "Battery")
            if state.hasBattery {
                HStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .stroke(Color.white.opacity(0.15), lineWidth: 5)
                        Circle()
                            .trim(from: 0, to: CGFloat(state.percent) / 100)
                            .stroke(color(for: state), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        if state.isCharging || state.isPluggedIn {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(color(for: state))
                        }
                    }
                    .frame(width: 38, height: 38)
                    Text("\(state.percent)%")
                        .font(.system(size: 24, weight: .semibold, design: .rounded))
                }
                Text(state.summary)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.8))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                HintText(text: "No battery found")
            }
        }
    }

    private func color(for state: BatteryMonitor.State) -> Color {
        if state.isCharging || state.isPluggedIn { return .green }
        if state.percent <= 10 { return .red }
        if state.percent <= 20 { return .orange }
        return .white
    }
}

// MARK: Shelf

struct ShelfView: View {
    @ObservedObject var shelf: ShelfStore
    var isDropTargeted: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                CardTitle(text: "Shelf")
                Spacer()
                if !shelf.items.isEmpty {
                    Button {
                        shelf.airDropAll()
                    } label: {
                        Label("AirDrop", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.plain)
                    .help("Send everything on the shelf with AirDrop")
                    Button("Clear") { shelf.removeAll() }
                        .buttonStyle(.plain)
                }
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Color.white.opacity(0.6))

            if shelf.items.isEmpty {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(
                        Color.white.opacity(isDropTargeted ? 0.6 : 0.2),
                        style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])
                    )
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color.white.opacity(isDropTargeted ? 0.08 : 0))
                    )
                    .overlay(
                        VStack(spacing: 4) {
                            Image(systemName: "tray.and.arrow.down")
                                .font(.system(size: 18))
                            Text("Drop files here")
                                .font(.system(size: 11))
                        }
                        .foregroundStyle(Color.white.opacity(0.55))
                    )
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(shelf.items) { item in
                            ShelfItemView(item: item, shelf: shelf)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.white.opacity(isDropTargeted ? 0.08 : 0))
                )
            }
        }
    }
}

struct ShelfItemView: View {
    let item: ShelfItem
    @ObservedObject var shelf: ShelfStore
    @State private var isHovering = false

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.path))
                .resizable()
                .interpolation(.high)
                .frame(width: 44, height: 44)
            Text(item.name)
                .font(.system(size: 10))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: 68)
        }
        .padding(4)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.white.opacity(isHovering ? 0.1 : 0))
        )
        .overlay(alignment: .topTrailing) {
            if isHovering {
                Button {
                    shelf.remove(item)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(Color.white.opacity(0.85))
                }
                .buttonStyle(.plain)
                .help("Remove from shelf")
            }
        }
        .onHover { isHovering = $0 }
        .help(item.path)
        .onTapGesture(count: 2) {
            NSWorkspace.shared.open(item.url)
        }
        .onDrag {
            NSItemProvider(contentsOf: item.url) ?? NSItemProvider()
        }
        .contextMenu {
            Button("Open") { NSWorkspace.shared.open(item.url) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            Button("Copy Path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.path, forType: .string)
            }
            Button("AirDrop") { shelf.airDrop([item]) }
            Divider()
            Button("Remove from Shelf") { shelf.remove(item) }
        }
    }
}
