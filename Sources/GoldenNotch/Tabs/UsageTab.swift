import SwiftUI

/// One provider's numbers, in the shape the Usage section draws.
struct UsageSummary: Equatable {
    struct Gauge: Equatable {
        var label: String
        var used: Double
        var resets: Date?
    }

    struct Day: Equatable {
        var date: Date
        var tokens: Int
        var replies: Int
    }

    var name: String
    var detail: String
    var plan: String?
    var gauges: [Gauge]
    var days: [Day]
    /// Why there are no gauges, in a sentence.
    var problem: String?
    var updated: Date?

    var today: Day? { days.last }
    var weekTokens: Int { days.reduce(0) { $0 + $1.tokens } }
    var weekReplies: Int { days.reduce(0) { $0 + $1.replies } }

    /// "resets in 2h 14m", "resets in 3d 4h", "resets in 12m".
    static func resetText(_ date: Date?, now: Date = Date()) -> String? {
        guard let date else { return nil }
        let minutes = Int((date.timeIntervalSince(now) / 60).rounded())
        guard minutes > 0 else { return "resets now" }
        let days = minutes / 1440, hours = (minutes % 1440) / 60, rest = minutes % 60
        if days > 0 { return hours > 0 ? "resets in \(days)d \(hours)h" : "resets in \(days)d" }
        if hours > 0 { return rest > 0 ? "resets in \(hours)h \(rest)m" : "resets in \(hours)h" }
        return "resets in \(rest)m"
    }

    static func claude(_ usage: ClaudeUsage) -> UsageSummary? {
        guard usage.found || usage.limits != nil else { return nil }
        var gauges: [Gauge] = []
        if let limits = usage.limits {
            if let session = limits.session { gauges.append(Gauge(label: "Session", used: session, resets: limits.sessionResets)) }
            if let week = limits.week { gauges.append(Gauge(label: "Week", used: week, resets: limits.weekResets)) }
        }
        return UsageSummary(
            name: "Claude", detail: "Claude Code on this Mac", plan: nil, gauges: gauges,
            days: usage.days.map { Day(date: $0.date, tokens: $0.tokens, replies: $0.replies) },
            problem: gauges.isEmpty ? (usage.limitsProblem ?? (Prefs.claudeLimits ? "Plan limits aren't available right now." : "Plan limits are turned off in Settings.")) : nil,
            updated: usage.limits?.fetchedAt
        )
    }

    static func codex(_ usage: CodexUsage) -> UsageSummary? {
        guard usage.found else { return nil }
        let gauges = (usage.limits?.list ?? []).map { Gauge(label: $0.label, used: $0.used, resets: $0.resets) }
        return UsageSummary(
            name: "OpenAI", detail: "Codex on this Mac", plan: usage.limits?.plan?.capitalized, gauges: gauges,
            days: usage.days.map { Day(date: $0.date, tokens: $0.tokens, replies: $0.replies) },
            problem: gauges.isEmpty ? "Limits show up after Codex next runs." : nil,
            updated: usage.limits?.asOf
        )
    }
}

/// Claude and OpenAI usage side by side: how full each plan limit is, when it resets, and a bar
/// for each of the last seven days. Either one alone takes the whole width.
struct UsageTab: View {
    @ObservedObject var claude: ClaudeUsage
    @ObservedObject var codex: CodexUsage

    static let claudeTint = Color(red: 0.85, green: 0.47, blue: 0.34)
    static let openAITint = Color(red: 0.25, green: 0.78, blue: 0.62)

    var body: some View {
        let cards: [(UsageSummary, Color)] = [
            UsageSummary.claude(claude).map { ($0, Self.claudeTint) },
            UsageSummary.codex(codex).map { ($0, Self.openAITint) },
        ].compactMap { $0 }
        Group {
            if cards.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "chart.bar.xaxis").font(.system(size: 22)).foregroundStyle(Theme.tertiary)
                    Text("No usage yet").font(.system(size: 13, weight: .semibold))
                    Text("Use Claude Code or OpenAI's Codex on this Mac and its numbers appear here.")
                        .font(.system(size: 11.5)).foregroundStyle(Theme.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 10) {
                    ForEach(cards.indices, id: \.self) { index in
                        UsageCard(summary: cards[index].0, tint: cards[index].1, roomy: cards.count == 1)
                    }
                }
            }
        }
        .onAppear {
            claude.refresh()
            claude.refreshLimits(minInterval: 60)
            codex.refresh()
        }
    }
}

private struct UsageCard: View {
    let summary: UsageSummary
    let tint: Color
    /// Alone on the panel: everything gets more room.
    let roomy: Bool

    var body: some View {
        NotchCard(padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Circle().fill(tint).frame(width: 9, height: 9)
                    Text(summary.name).font(.system(size: 14, weight: .semibold))
                    if let plan = summary.plan {
                        Text(plan)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(tint)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Capsule().fill(tint.opacity(0.16)))
                    }
                    Text(summary.detail).font(.system(size: 11)).foregroundStyle(Theme.tertiary).lineLimit(1)
                    Spacer(minLength: 4)
                    if let updated = summary.updated {
                        // A fixed time, not a ticking "2 min ago": nothing here redraws while you look at it.
                        Text("as of \(updated.formatted(date: Calendar.current.isDateInToday(updated) ? .omitted : .abbreviated, time: .shortened))")
                            .font(.system(size: 10.5)).foregroundStyle(Theme.tertiary)
                            .help("When these limits were last read")
                    }
                }

                HStack(alignment: .center, spacing: roomy ? 28 : 14) {
                    if summary.gauges.isEmpty {
                        Text(summary.problem ?? "")
                            .font(.system(size: 11.5)).foregroundStyle(Theme.secondary)
                            .frame(maxWidth: roomy ? 260 : 150, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        ForEach(summary.gauges.indices, id: \.self) { index in
                            UsageRing(gauge: summary.gauges[index], tint: tint)
                        }
                    }
                    Spacer(minLength: 0)
                    UsageWeek(days: summary.days, tint: tint)
                        .frame(width: roomy ? 300 : 132, height: 86)
                }
                .frame(maxHeight: .infinity)

                HStack(spacing: 8) {
                    UsageStat(title: "Today", value: ClaudeUsage.short(summary.today?.tokens ?? 0))
                    UsageStat(title: "7 days", value: ClaudeUsage.short(summary.weekTokens))
                    UsageStat(title: "Replies", value: "\(summary.weekReplies)")
                }
            }
        }
    }
}

/// A ring that fills with how much of a limit is used: the provider's color normally, amber past
/// three quarters, red past nine tenths.
private struct UsageRing: View {
    let gauge: UsageSummary.Gauge
    let tint: Color
    @State private var shown = SnapshotMode.isActive

    static func color(_ used: Double, tint: Color) -> Color {
        used >= 0.9 ? ActivityTint.needsYou.color() : used >= 0.75 ? ActivityTint.yellow.color() : tint
    }

    var body: some View {
        let color = Self.color(gauge.used, tint: tint)
        VStack(spacing: 5) {
            ZStack {
                Circle().stroke(Color.white.opacity(0.09), lineWidth: 7)
                Circle()
                    .trim(from: 0, to: shown ? max(0.012, min(gauge.used, 1)) : 0)
                    .stroke(AngularGradient(colors: [color.opacity(0.55), color], center: .center, startAngle: .degrees(0), endAngle: .degrees(360 * max(gauge.used, 0.05))),
                            style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(Int((gauge.used * 100).rounded()))%")
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
            .frame(width: 70, height: 70)
            Text(gauge.label).font(.system(size: 11.5, weight: .medium))
            Text(UsageSummary.resetText(gauge.resets) ?? " ")
                .font(.system(size: 10)).foregroundStyle(Theme.tertiary).lineLimit(1)
        }
        .frame(minWidth: 84)
        .onAppear {
            if Motion.reduced { shown = true } else { withAnimation(.easeOut(duration: 0.7)) { shown = true } }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(gauge.label) limit, \(Int((gauge.used * 100).rounded())) percent used")
    }
}

/// A bar for each of the last seven days, today brightest, with the weekday under each.
private struct UsageWeek: View {
    let days: [UsageSummary.Day]
    let tint: Color

    private static let weekday: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEEE"
        return formatter
    }()

    var body: some View {
        let top = max(days.map(\.tokens).max() ?? 0, 1)
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(days.indices, id: \.self) { index in
                let day = days[index]
                let isToday = index == days.count - 1
                VStack(spacing: 4) {
                    GeometryReader { proxy in
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(day.tokens == 0 ? Color.white.opacity(0.1) : tint.opacity(isToday ? 1 : 0.5))
                                .frame(height: max(3, proxy.size.height * CGFloat(day.tokens) / CGFloat(top)))
                        }
                    }
                    Text(Self.weekday.string(from: day.date))
                        .font(.system(size: 9.5, weight: isToday ? .bold : .regular))
                        .foregroundStyle(isToday ? Color.white : Theme.tertiary)
                }
                .frame(maxWidth: .infinity)
                .help("\(day.date.formatted(date: .abbreviated, time: .omitted)): \(ClaudeUsage.short(day.tokens)) tokens, \(day.replies) replies")
            }
        }
    }
}

private struct UsageStat: View {
    let title: String
    let value: String

    var body: some View {
        HStack(spacing: 5) {
            Text(title).font(.system(size: 10.5)).foregroundStyle(Theme.tertiary)
            Text(value).font(.system(size: 12, weight: .semibold, design: .rounded)).monospacedDigit()
        }
        .padding(.horizontal, 9).padding(.vertical, 5)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.05)))
    }
}
