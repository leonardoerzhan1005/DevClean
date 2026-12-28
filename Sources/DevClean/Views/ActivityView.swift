import SwiftUI
import Charts

/// My Activity: how much space DevClean recovered, when and from where.
/// On top — the all-time total, below — a chart for the selected period,
/// a breakdown by section and a feed of recent events.
struct ActivityView: View {
    @EnvironmentObject private var model: AppModel
    @State private var period: Period = .quarter

    enum Period: String, CaseIterable {
        case month = "30 days", quarter = "3 months", year = "Year"
        var days: Int { switch self { case .month: 30; case .quarter: 91; case .year: 365 } }
        var bucket: Calendar.Component { self == .year ? .month : .weekOfYear }
    }

    private var cleans: [ActivityEntry] { model.activity.filter { $0.kind == .clean } }
    private var inPeriod: [ActivityEntry] {
        let from = Calendar.current.date(byAdding: .day, value: -period.days, to: Date()) ?? .distantPast
        return cleans.filter { $0.date >= from }
    }

    var body: some View {
        AdaptiveScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                header
                if cleans.isEmpty {
                    empty
                } else {
                    hero.appear(index: 0)
                    HStack(alignment: .top, spacing: Theme.Space.l) {
                        chartCard.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        breakdownCard.frame(width: 300)
                    }
                    // Both cards share one height — the taller one's.
                    .fixedSize(horizontal: false, vertical: true)
                    .appear(index: 1)
                    timeline.appear(index: 2)
                }
            }
            .padding(Theme.Space.xl)
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .lastTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text("My Activity")
                    .font(.system(size: 30, weight: .regular))
                    .foregroundStyle(.white)
                Text("How much space DevClean has recovered, and from where")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.65))
            }
            Spacer()
            if !cleans.isEmpty {
                Picker("", selection: $period) {
                    ForEach(Period.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 260)
            }
        }
    }

    // MARK: Total

    private var hero: some View {
        let total = cleans.reduce(Int64(0)) { $0 + $1.bytes }
        let items = cleans.reduce(0) { $0 + $1.items }
        let scans = model.activity.filter { $0.kind == .scan }.count
        let first = model.activity.map(\.date).min() ?? Date()
        let last = cleans.map(\.date).max()

        let disk = model.volume.total
        let share = disk > 0 ? Double(total) / Double(disk) : 0

        return VStack(spacing: Theme.Space.l) {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                HStack(spacing: Theme.Space.m) {
                    SystemIcon(name: SystemIcon.disk, fallback: "internaldrive")
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Freed up with DevClean").font(.headline)
                        Text("since \(first.formatted(.dateTime.day().month(.wide).year().locale(Locale.ui)))")
                            .font(.callout).foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                }
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                    Text(total.formattedBytes)
                        .font(.system(size: 34, weight: .semibold))
                        .foregroundStyle(.white)
                        .numeric()
                        .contentTransition(.numericText())
                    if disk > 0 {
                        Text("that's \(Int((share * 100).rounded()))% of the disk")
                            .font(.callout).foregroundStyle(Theme.textSecondary)
                    }
                }
                TickBar(segments: [TickSegment(share: min(1, share), color: Theme.accent)])
                    .frame(height: 14)
            }
            .card(padding: Theme.Space.l)

            HStack(spacing: Theme.Space.l) {
                stat("FullTrashIcon", "trash.fill", "\(cleans.count)",
                     word(cleans.count, "cleanup", "cleanups"))
                stat("MultipleItemsIcon", "doc.on.doc.fill", "\(items)",
                     word(items, "item deleted", "items deleted"))
                stat("MagnifyingGlassIcon", "magnifyingglass", "\(scans)",
                     word(scans, "scan", "scans"))
                stat("Clock", "clock.fill",
                     last.map { $0.formatted(.relative(presentation: .named).locale(Locale.ui)) } ?? "—",
                     "last cleanup")
            }
        }
    }

    private func stat(_ icon: String, _ symbol: String, _ value: String, _ caption: String) -> some View {
        HStack(spacing: Theme.Space.m) {
            SystemIcon(name: icon, fallback: symbol, size: 36)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(value)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
                    .numeric()
                Text(caption).font(.callout).foregroundStyle(Theme.textSecondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .layoutPriority(1)
            Spacer(minLength: 0)
        }
        .card(padding: Theme.Space.l)
        .accessibilityElement(children: .combine)
    }

    /// Just the word, without the number: the number sits on its own line.
    private func word(_ count: Int, _ one: String, _ many: String) -> String {
        String(plural(count, one, many).drop { !$0.isLetter })
    }

    // MARK: Chart

    private struct Bucket: Identifiable {
        var start: Date
        var bytes: Int64
        var id: Date { start }
    }

    private var buckets: [Bucket] {
        let cal = Calendar.current
        let comp = period.bucket
        var starts: [Date] = []
        var cursor = cal.dateInterval(of: comp, for: Date())?.start ?? Date()
        let from = cal.date(byAdding: .day, value: -period.days, to: Date()) ?? Date()
        while cursor >= (cal.dateInterval(of: comp, for: from)?.start ?? from) {
            starts.append(cursor)
            cursor = cal.date(byAdding: comp, value: -1, to: cursor) ?? from
        }
        var sums: [Date: Int64] = [:]
        for e in inPeriod {
            if let s = cal.dateInterval(of: comp, for: e.date)?.start { sums[s, default: 0] += e.bytes }
        }
        return starts.reversed().map { Bucket(start: $0, bytes: sums[$0] ?? 0) }
    }

    /// Ticks per bar.
    private static let ticks = 20

    /// Top of the scale — a round number that divides into four labels.
    private static func roundTop(_ gb: Double) -> Double {
        guard gb > 0 else { return 1 }
        let power = pow(10, floor(log10(gb)))
        return ([1, 2, 4, 6, 8, 10].first { $0 * power >= gb } ?? 10) * power
    }

    private var chartCard: some View {
        let freed = inPeriod.reduce(Int64(0)) { $0 + $1.bytes }
        let data = buckets
        let top = Self.roundTop(Double(data.map(\.bytes).max() ?? 0) / 1e9)
        let step = top / Double(Self.ticks)
        return VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(alignment: .firstTextBaseline) {
                Text(period == .year ? "By month" : "By week")
                    .font(.headline)
                Spacer()
                Text(freed.formattedBytes)
                    .font(.headline)
                Text("in this period")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.55))
            }
            .foregroundStyle(.white)

            // A bar is built from ticks, like the bars on Overview. Empty ticks
            // are visible too: they show the height, so no grid is needed.
            Chart {
                ForEach(data) { b in
                    let filled = b.bytes > 0 ? max(1, Int((Double(b.bytes) / 1e9 / step).rounded())) : 0
                    ForEach(0..<Self.ticks, id: \.self) { tick in
                        RectangleMark(x: .value("Period", b.start, unit: period.bucket),
                                      yStart: .value("from", Double(tick) * step),
                                      yEnd: .value("to", (Double(tick) + 0.76) * step),
                                      width: .ratio(0.86))
                            .foregroundStyle(tick < filled ? Theme.accent : TickSegment.empty)
                            .cornerRadius(1.5)
                            .accessibilityHidden(tick > 0)
                            .accessibilityLabel(b.start.formatted(.dateTime.day().month(.wide).locale(Locale.ui)))
                            .accessibilityValue(b.bytes.formattedBytes)
                    }
                }
            }
            .chartYScale(domain: 0...top)
            .chartYAxis {
                AxisMarks(position: .leading, values: [0, top / 4, top / 2, top * 3 / 4, top]) { v in
                    AxisValueLabel {
                        if let gb = v.as(Double.self) { Text("\(gb.formatted(.number.precision(.fractionLength(0...2)).locale(Locale.ui))) GB") }
                    }
                    .foregroundStyle(.white.opacity(0.5))
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 6)) { v in
                    AxisValueLabel(collisionResolution: .greedy(minimumSpacing: 8)) {
                        if let d = v.as(Date.self) {
                            Text(period == .year
                                 ? d.formatted(.dateTime.month(.abbreviated).locale(Locale.ui))
                                 : d.formatted(.dateTime.day().month(.abbreviated).locale(Locale.ui)))
                        }
                    }
                    .foregroundStyle(.white.opacity(0.5))
                }
            }
            .frame(minHeight: 210, maxHeight: .infinity)
            .animation(Theme.Motion.gentle, value: period)
        }
        .padding(Theme.Space.l)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(GlassPanel(radius: Theme.Radius.m))
    }

    // MARK: Breakdown

    private var breakdownCard: some View {
        var sums: [AppSection: Int64] = [:]
        for e in inPeriod { sums[e.appSection ?? .dashboard, default: 0] += e.bytes }
        let rows = sums.sorted { $0.value > $1.value }
        let top = rows.first?.value ?? 1

        return VStack(alignment: .leading, spacing: Theme.Space.m) {
            Text("Where the space came from")
                .font(.headline)
                .foregroundStyle(.white)
            if rows.isEmpty {
                Text("No cleanups in this period.")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.6))
            }
            ForEach(rows, id: \.key) { section, bytes in
                HStack(spacing: Theme.Space.m) {
                    SystemIcon(name: SystemIcon.name(for: section), fallback: section.symbol, size: 26)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(section.title).foregroundStyle(Theme.textSecondary)
                            Spacer()
                            Text(bytes.formattedBytes).fontWeight(.semibold).numeric()
                        }
                        .font(.callout)
                        TickBar(segments: [TickSegment(share: Double(bytes) / Double(max(top, 1)),
                                                       color: Theme.accent)])
                            .frame(height: 8)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(Theme.Space.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(GlassPanel(radius: Theme.Radius.m))
    }

    // MARK: Feed

    private var timeline: some View {
        let recent = Array(model.activity.sorted { $0.date > $1.date }.prefix(12))
        return VStack(alignment: .leading, spacing: 0) {
            Text("Recent events")
                .font(.headline)
                .foregroundStyle(.white)
                .padding(.bottom, Theme.Space.m)
            ForEach(Array(recent.enumerated()), id: \.element.id) { index, e in
                let section = e.appSection ?? .dashboard
                let isScan = e.kind == .scan
                HStack(spacing: Theme.Space.m) {
                    SystemIcon(name: isScan ? "MagnifyingGlassIcon" : SystemIcon.name(for: section),
                               fallback: isScan ? "magnifyingglass" : section.symbol, size: 30)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(isScan ? "Scan" : "Cleanup · \(section.title)")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                        Text(subtitle(e))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    Spacer()
                    Text(isScan ? "found \(e.bytes.formattedBytes)" : "−\(e.bytes.formattedBytes)")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isScan ? Theme.textSecondary : Theme.textPrimary)
                }
                .frame(height: 50)
                .overlay(alignment: .bottom) {
                    if index < recent.count - 1 {
                        Rectangle().fill(Theme.stroke).frame(height: 1).padding(.leading, 42)
                    }
                }
            }
        }
        .padding(Theme.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GlassPanel(radius: Theme.Radius.m))
    }

    private func subtitle(_ e: ActivityEntry) -> String {
        let when = e.date.formatted(.dateTime.day().month(.wide).hour().minute().locale(Locale.ui))
        if e.kind == .scan { return e.items > 0 ? "\(when) · \(plural(e.items, "project", "projects"))" : when }
        return e.items > 0 ? "\(when) · \(plural(e.items, "item", "items"))" : when
    }

    // MARK: Empty

    private var empty: some View {
        VStack(spacing: Theme.Space.l) {
            Orb3D(symbol: "chart.bar.fill", color: .hex(0x22C3EE), shape: .squircle, size: 170, tilt: 0.7)
                .frame(height: 210)
            Text("Your cleanup history will appear here")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.white)
            Text("Every cleanup and every scan lands here: how much space was recovered, when, and from which section.")
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.65))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            Button("Go to Overview") { model.section = .dashboard }
                .buttonStyle(PrimaryButtonStyle())
                .padding(.top, Theme.Space.s)
        }
        .frame(maxWidth: .infinity, minHeight: 520)
    }
}

/// Section colors for the 3D icons and bars — the same as on the Overview cards.
enum OrbColor {
    static func of(_ section: AppSection) -> Color {
        switch section {
        case .projects: return .hex(0x2F7BFF)
        case .caches: return .hex(0x22C3EE)
        case .simulators: return .hex(0x8E9AAF)
        case .findings: return .hex(0x2F7BFF)
        case .git: return .hex(0x22C3EE)
        case .diskMap: return .hex(0x7F8AFA)
        case .bigFiles: return .hex(0xF0A030)
        case .apps: return .hex(0x3B8BF0)
        case .system: return .hex(0x22C3EE)
        default: return .hex(0x2F7BFF)
        }
    }
}
