import SwiftUI

struct CachesView: View {
    @EnvironmentObject private var model: AppModel
    @State private var expanded: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(
                title: "Tool caches",
                subtitle: "Shared by all projects: packages, indexes, builds",
                trailing: nil
            )
            .padding(.horizontal, Theme.Space.xl).padding(.top, Theme.Space.xl).padding(.bottom, Theme.Space.l)

            if model.isScanning && model.cacheGroups.isEmpty {
                LoadingPanel(title: "Measuring tool caches",
                             detail: model.progress.detail,
                             hint: "Looking at the global caches of npm, pip, Gradle, Xcode and the rest — each has its own risk level.",
                             symbol: "shippingbox.fill")
            } else if model.cacheGroups.isEmpty && model.docker.state == .notInstalled {
                EmptyStateView(
                    symbol: "shippingbox",
                    title: model.hasScannedOnce ? "No caches found" : "Not scanned yet",
                    message: model.hasScannedOnce
                        ? "It looks like your dev tools haven't cached anything yet."
                        : "Click “Scan” on the left.",
                    actionTitle: model.hasScannedOnce ? nil : "Scan",
                    action: model.hasScannedOnce ? nil : { model.scan() }
                )
            } else {
                GeometryReader { geo in
                    let density = RowDensity(contentWidth: geo.size.width)
                    let top = model.cacheGroups.flatMap(\.items).map(\.size).max() ?? 0
                    AdaptiveScrollView {
                    LazyVStack(alignment: .leading, spacing: Theme.Space.l) {
                        if model.cachesTotal > 0 { summaryCard.appear() }
                        DockerCard(density: density).appear()
                        // Empty groups are hidden: there is nothing to clean in them.
                        ForEach(Array(model.cacheGroups.filter { $0.size > 0 }.enumerated()), id: \.element.id) { index, group in
                            CacheGroupView(group: group, expanded: $expanded, density: density, top: top)
                                .appear(index: min(index + 1, 9))
                        }
                    }
                    .padding(.horizontal, Theme.Space.xl)
                    .padding(.bottom, model.selectedCount > 0 ? 80 : Theme.Space.xl)
                    }
                }
            }
        }
    }

    /// What the caches are made of: what comes back on its own, what has to be downloaded,
    /// and what is better checked first.
    private var summaryCard: some View {
        let items = model.cacheGroups.flatMap(\.items)
        let total = Double(max(model.cachesTotal, 1))
        let parts = [CacheRisk.safe, .download, .careful].map { risk in
            (risk: risk, size: items.filter { $0.risk == risk }.reduce(Int64(0)) { $0 + $1.size })
        }
        let safe = items.filter { $0.deletable && $0.risk == .safe && $0.size > 0 }
        return VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(spacing: Theme.Space.m) {
                SystemIcon(name: SystemIcon.name(for: .caches), fallback: "shippingbox.fill")
                    .accessibilityHidden(true)
                Text(model.cachesTotal.formattedBytes)
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(.white)
                    .numeric()
                    .contentTransition(.numericText())
                Text("in caches, not counting Docker")
                    .font(.callout)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                Spacer(minLength: Theme.Space.s)
                Button("Select safe") {
                    withAnimation(Theme.Motion.snappy) { model.setSelection(safe.map(\.id), on: true) }
                }
                .buttonStyle(SoftButtonStyle())
                .fixedSize()
                .disabled(safe.isEmpty)
                .help("Select what gets recreated on its own. Nothing is deleted on its own.")
            }
            TickBar(segments: parts.map { TickSegment(share: Double($0.size) / total, color: $0.risk.tickColor) })
                .frame(height: 14)
            HStack(spacing: Theme.Space.l) {
                ForEach(parts.filter { $0.size > 0 }, id: \.risk) { part in
                    LegendDot(color: part.risk.tickColor, title: part.risk.legend, value: part.size.formattedBytes)
                }
            }
            .lineLimit(1)
        }
        .card()
    }
}

private extension CacheRisk {
    var tickColor: Color {
        switch self {
        case .safe: return Theme.accent
        case .download: return .hex(0x8DB8FF)
        case .careful: return Color.primary.opacity(0.5)
        }
    }

    var legend: String {
        switch self {
        case .safe: return "Comes back on its own"
        case .download: return "Downloads again"
        case .careful: return "Check first"
        }
    }
}

private extension CacheGroup {
    /// The group's system icon.
    var icon: String {
        switch id {
        case "app-caches": return "ApplicationsFolderIcon"
        case "system-caches": return "LibraryFolderIcon"
        case "logs": return "GenericDocumentIcon"
        case "installers": return "DownloadsFolder"
        case "device-backups": return "com.apple.iphone-x-1"
        default: return "DeveloperFolderIcon"
        }
    }
}

struct CacheGroupView: View {

    @EnvironmentObject private var model: AppModel
    var group: CacheGroup
    @Binding var expanded: Set<String>
    /// Density comes from the screen: the group is used both in "Caches",
    /// and in "System Junk", and must not decide for itself.
    var density: RowDensity = .full
    /// The largest cache on screen — the length of the full bar.
    var top: Int64 = 0

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(spacing: Theme.Space.m) {
                SystemIcon(name: group.icon, fallback: group.symbol, size: 32)
                    .accessibilityHidden(true)
                Text(group.title).font(.headline)
                Spacer()
                Text(group.size.formattedBytes)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .numeric()
            }

            VStack(spacing: 6) {
                ForEach(Array(group.items.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { Rectangle().fill(Theme.stroke).frame(height: 1).padding(.leading, 40) }
                    CacheRowView(item: item, expanded: $expanded, density: density, top: top)
                }
            }
        }
        .card()
    }
}

struct CacheRowView: View {
    @EnvironmentObject private var model: AppModel
    var item: CacheItem
    @Binding var expanded: Set<String>

    var density: RowDensity = .full
    var top: Int64 = 0

    @State private var hovering = false
    private var isExpanded: Bool { expanded.contains(item.id) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                SelectBox(isOn: model.isSelected(item.id), enabled: item.deletable && item.size > 0) {
                    model.toggle(item.id)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: Theme.Space.s - 2) {
                        // The cache name does not wrap: "Playwright / browsers"
                        // on two lines broke the height and the row looked ragged.
                        Text(item.title)
                            .font(Theme.Typo.body.weight(.semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(minWidth: 96, alignment: .leading)
                            .layoutPriority(2)
                        // A colored badge only where something needed could be lost.
                        if item.risk == .careful {
                            Pill(text: item.risk.title, color: Theme.warn)
                        }
                        if !item.deletable {
                            Pill(text: "view only", color: Theme.textTertiary, quiet: true)
                        }
                    }
                    Text(item.detail)
                        .font(Theme.Typo.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let command = item.command {
                        Text(command)
                            .font(Theme.Typo.mono)
                            .foregroundStyle(Theme.textTertiary)
                            .textSelection(.enabled)
                    }
                }

                Spacer(minLength: 10)

                if density.showsWeight {
                    TickBar(segments: [TickSegment(share: Double(item.size) / Double(max(top, 1)),
                                                   color: item.risk.tickColor)])
                        .frame(width: 126, height: 10)
                }

                Text(item.size.formattedBytes)
                    .font(Theme.Typo.metric(13))
                    .foregroundStyle(item.size > 0 ? Theme.textPrimary : Theme.textTertiary)
                    .frame(width: 82, alignment: .trailing)

                RowIconButton(symbol: "folder", tint: Theme.textTertiary,
                              help: "Show in Finder") {
                    Cleaner.revealInFinder(item.path)
                }

                RowIconButton(symbol: "chevron.right",
                              help: "Show subfolders",
                              rotated: isExpanded,
                              enabled: !item.children.isEmpty) {
                    withAnimation(Theme.Motion.gentle) {
                        if isExpanded { expanded.remove(item.id) } else { expanded.insert(item.id) }
                    }
                }
            }
            .padding(.vertical, Theme.Space.s - 2)
            .padding(.horizontal, Theme.Space.s)
            .background(
                // A row inside a group card: selection uses the accent,
                // hover — the same light as on cards, only weaker.
                RoundedRectangle(cornerRadius: Theme.Radius.xs, style: .continuous)
                    .fill(model.isSelected(item.id)
                          ? Theme.accent.opacity(0.10)
                          : Theme.cardHover.opacity(hovering ? 0.5 : 0))
            )
            .animation(Theme.Motion.quick, value: hovering)
            .onHover { hovering = $0 }
            .help(item.childrenOnly && item.deletable ? "Only the contents are cleaned, the folder itself stays" : "")

            if isExpanded && !item.children.isEmpty {
                VStack(spacing: Theme.Space.xs - 1) {
                    ForEach(item.children) { child in
                        HStack(spacing: Theme.Space.m - 2) {
                            SelectBox(isOn: model.isSelected(child.id), enabled: child.deletable) {
                                model.toggle(child.id)
                            }
                            Text(child.title)
                                .font(Theme.Typo.mono)
                                .foregroundStyle(Theme.textSecondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Text(child.size.formattedBytes)
                                .font(Theme.Typo.metric(11))
                                .foregroundStyle(Theme.textSecondary)
                                .frame(width: 72, alignment: .trailing)
                        }
                        .padding(.vertical, 3)
                        .padding(.leading, 30)
                        .padding(.trailing, 8)
                    }
                }
                .padding(.bottom, 6)
            }
        }
    }
}
