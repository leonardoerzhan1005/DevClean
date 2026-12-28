import SwiftUI
import AppKit

/// App Manager: a summary with a bar, filters on the left, on the right a list with
/// checkboxes. The delete bar appears at the bottom when something is selected.
struct AppsView: View {
    @EnvironmentObject private var model: AppModel

    enum Mode: Hashable { case uninstaller, leftovers }
    enum Filter: Hashable {
        case all, unused, withLeftovers, selected
        case appStore, otherStore
        case vendor(String)
    }
    enum Sort: String, CaseIterable { case size = "Size", name = "Name", lastUsed = "Last used" }

    @State private var mode: Mode = .uninstaller
    @State private var filter: Filter = .all
    @State private var sort: Sort = .size
    @State private var search = ""
    @State private var checkedApps: Set<String> = []
    @State private var checkedOrphans: Set<String> = []
    @State private var detailApp: InstalledApp? = nil
    @State private var confirmRemove = false

    var body: some View {
        Group {
            if model.isScanningApps {
                LoadingPanel(
                    title: "Analyzing apps",
                    detail: model.sideProgress.detail,
                    hint: "Measuring each app together with its settings, cache and container, then looking for leftovers of apps already removed.",
                    symbol: "square.stack.3d.down.right.fill")
            } else if model.appsSnapshot.apps.isEmpty {
                EmptyStateView(symbol: "square.stack.3d.down.right",
                               title: "Apps not scanned yet",
                               message: "DevClean will look through /Applications, measure sizes together with related files and find leftovers of apps already removed.",
                               actionTitle: "Scan",
                               action: { model.scanApps() })
            } else {
                panel
            }
        }
        .onAppear { model.scanAppsIfNeeded() }
        .sheet(item: $detailApp) { app in UninstallSheet(app: app) }
        .confirmationDialog(confirmTitle, isPresented: $confirmRemove) {
            Button("Move to Trash", role: .destructive) { removeChecked() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(confirmMessage)
        }
    }

    // MARK: Panel

    private static let dataColor = Color.hex(0x8DB8FF)
    private static let orphansColor = Color.hex(0x4B5FA8)

    private var panel: some View {
        VStack(spacing: Theme.Space.l) {
            SectionHeader(title: "Apps",
                          subtitle: "Uninstall with settings and caches — everything goes to the Trash",
                          trailing: AnyView(tools))
            summaryCard
            GeometryReader { geo in
                HStack(alignment: .top, spacing: Theme.Space.l) {
                    filterColumn
                        .frame(width: 210)
                        .background(GlassPanel(radius: Theme.Radius.m))
                    // In a narrow window the row bar would take space from the name.
                    listColumn(showsBars: geo.size.width > 860)
                        .background(GlassPanel(radius: Theme.Radius.m))
                }
            }
            if selectedCount > 0 {
                bottomBar.transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(Theme.Space.xl)
        .animation(Theme.Motion.snappy, value: selectedCount > 0)
    }

    private var tools: some View {
        HStack(spacing: Theme.Space.s) {
            if model.isEnrichingApps {
                ProgressView().controlSize(.small)
                    .help("Still measuring app data…")
            }
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Theme.textTertiary)
                    .accessibilityHidden(true)
                TextField("Search", text: $search)
                    .textFieldStyle(.plain)
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 120)
            }
            .font(.callout)
            .padding(.horizontal, Theme.Space.m)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.08)))
            Menu {
                ForEach(Sort.allCases, id: \.self) { s in
                    Button(s.rawValue) { sort = s }
                }
            } label: {
                Text(sort.rawValue + " ▾")
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(SoftButtonStyle())
            .fixedSize()
            .help("Sort order")
            RowIconButton(symbol: "arrow.clockwise", help: "Rescan apps") { model.scanApps() }
        }
    }

    // MARK: Summary

    private var summaryCard: some View {
        let programs = userApps.reduce(Int64(0)) { $0 + $1.size }
        let data = userApps.reduce(Int64(0)) { $0 + $1.leftoversSize }
        let orphans = model.appsSnapshot.orphansSize
        let total = Double(max(programs + data + orphans, 1))
        return VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(spacing: Theme.Space.m) {
                SystemIcon(name: SystemIcon.name(for: .apps), fallback: "square.stack.3d.down.right.fill")
                    .accessibilityHidden(true)
                Text((programs + data + orphans).formattedBytes)
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(.white)
                    .numeric()
                    .contentTransition(.numericText())
                Text("used by apps and their files")
                    .font(.callout)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            TickBar(segments: [
                TickSegment(share: Double(programs) / total, color: Theme.accent),
                TickSegment(share: Double(data) / total, color: Self.dataColor),
                TickSegment(share: Double(orphans) / total, color: Self.orphansColor),
            ])
            .frame(height: 14)
            HStack(spacing: Theme.Space.l) {
                LegendDot(color: Theme.accent, title: "Apps", value: programs.formattedBytes)
                LegendDot(color: Self.dataColor, title: "Their data and caches", value: data.formattedBytes)
                if orphans > 0 {
                    LegendDot(color: Self.orphansColor, title: "Leftovers of removed apps", value: orphans.formattedBytes)
                }
            }
            .lineLimit(1)
        }
        .card()
    }

    // MARK: Filters

    private var filterColumn: some View {
        AdaptiveScrollView {
            VStack(alignment: .leading, spacing: 2) {
                filterRow("All apps", .all, userApps.count)
                filterRow("Unused", .unused, userApps.filter(isUnused).count)
                filterRow("With data", .withLeftovers, userApps.filter { !$0.leftovers.isEmpty }.count)
                filterRow("Selected", .selected, checkedApps.count)
                group("Already removed")
                row("Leftovers", on: mode == .leftovers, count: model.appsSnapshot.orphans.count) {
                    mode = .leftovers
                }
                group("Source")
                filterRow("App Store", .appStore, userApps.filter(isAppStore).count)
                filterRow("Not from App Store", .otherStore, userApps.filter { !isAppStore($0) }.count)
                if !vendors.isEmpty {
                    group("Developers")
                    ForEach(vendors, id: \.name) { v in
                        filterRow(v.name, .vendor(v.name), v.count)
                    }
                }
            }
            .padding(Theme.Space.m)
        }
    }

    private func group(_ title: String) -> some View {
        Text(title)
            .font(.callout)
            .foregroundStyle(Theme.textTertiary)
            .padding(.horizontal, Theme.Space.s + 2)
            .padding(.top, Theme.Space.m)
            .padding(.bottom, 4)
    }

    private func filterRow(_ title: String, _ value: Filter, _ count: Int) -> some View {
        row(title, on: mode == .uninstaller && filter == value, count: count) {
            mode = .uninstaller
            filter = value
        }
    }

    private func row(_ title: String, on: Bool, count: Int, pick: @escaping () -> Void) -> some View {
        Button {
            withAnimation(Theme.Motion.snappy) { pick() }
        } label: {
            HStack {
                Text(title).lineLimit(1)
                Spacer()
                Text("\(count)").numeric()
            }
            .font(.system(size: 13, weight: on ? .semibold : .regular))
            .foregroundStyle(on ? Theme.textPrimary : Theme.textSecondary)
            .padding(.horizontal, Theme.Space.s + 2)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.white.opacity(on ? 0.09 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: List

    private func listColumn(showsBars: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(mode == .uninstaller ? listTitle : "Leftovers of removed apps")
                        .font(.headline)
                    if mode == .leftovers {
                        Text("Settings and caches of apps that are no longer on this Mac")
                            .font(.callout)
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                Spacer()
                Button(allVisibleChecked ? "Deselect all" : "Select all") { toggleAllVisible() }
                    .buttonStyle(SoftButtonStyle())
            }
            .padding(.horizontal, Theme.Space.l)
            .padding(.top, Theme.Space.l)
            .padding(.bottom, Theme.Space.s)

            AdaptiveScrollView {
                LazyVStack(spacing: 2) {
                    if mode == .uninstaller {
                        if visibleApps.isEmpty {
                            emptyList("Nothing here — nothing matches this filter.")
                        }
                        let top = visibleApps.map(\.totalSize).max() ?? 0
                        ForEach(visibleApps) { app in appRow(app, top: showsBars ? top : nil) }
                    } else {
                        if model.appsSnapshot.orphans.isEmpty {
                            emptyList("No leftovers of removed apps were found.")
                        }
                        let top = visibleOrphans.map(\.size).max() ?? 0
                        ForEach(visibleOrphans) { orphan in orphanRow(orphan, top: showsBars ? top : nil) }
                    }
                }
                .padding(.horizontal, Theme.Space.s)
                .padding(.bottom, Theme.Space.s)
            }
        }
    }

    private func emptyList(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(Theme.textSecondary)
            .frame(maxWidth: .infinity, minHeight: 200)
    }

    /// `top` — the largest size in the list; without it the bar is not drawn.
    private func appRow(_ app: InstalledApp, top: Int64?) -> some View {
        let on = checkedApps.contains(app.id)
        return HStack(spacing: Theme.Space.m) {
            CheckMark(on: on) { toggle(app) }
            Image(nsImage: SystemIcon.image(forFile: app.url.path) ?? NSImage())
                .resizable()
                .interpolation(.high)
                .frame(width: 38, height: 38)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(app.name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text(subtitle(for: app))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: Theme.Space.m)
            if let top {
                TickBar(segments: [
                    TickSegment(share: Double(app.size) / Double(max(top, 1)), color: Theme.accent),
                    // Kilobytes of data should not take up a whole tick.
                    TickSegment(share: app.leftoversSize * 36 >= top
                                    ? Double(app.leftoversSize) / Double(max(top, 1)) : 0,
                                color: Self.dataColor),
                ])
                .frame(width: 126, height: 10)
            }
            Text(app.totalSize.formattedBytes)
                .font(Theme.Typo.metric(12.5))
                .foregroundStyle(Theme.textPrimary)
                .numeric()
                .frame(width: 72, alignment: .trailing)
            Button { detailApp = app } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.textTertiary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Details and uninstalling separately")
        }
        .padding(.horizontal, Theme.Space.s)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Theme.accent.opacity(on ? 0.16 : 0)))
        .contentShape(Rectangle())
        .onTapGesture { toggle(app) }
    }

    private func orphanRow(_ orphan: OrphanLeftover, top: Int64?) -> some View {
        let on = checkedOrphans.contains(orphan.id)
        return HStack(spacing: Theme.Space.m) {
            CheckMark(on: on) { toggle(orphan) }
            SystemIcon(name: "GenericFolderIcon", fallback: "folder.fill", size: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(orphan.bundleID)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(orphan.items.map(\.kind).joined(separator: " · "))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: Theme.Space.m)
            if let top {
                TickBar(segments: [
                    TickSegment(share: Double(orphan.size) / Double(max(top, 1)), color: Self.orphansColor),
                ])
                .frame(width: 126, height: 10)
            }
            Text(orphan.size.formattedBytes)
                .font(Theme.Typo.metric(12.5))
                .foregroundStyle(Theme.textPrimary)
                .numeric()
                .frame(width: 72, alignment: .trailing)
            Button {
                if let first = orphan.items.first { Cleaner.revealInFinder(first.url) }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.textTertiary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Show in Finder")
        }
        .padding(.horizontal, Theme.Space.s)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Theme.accent.opacity(on ? 0.16 : 0)))
        .contentShape(Rectangle())
        .onTapGesture { toggle(orphan) }
    }

    // MARK: Bottom bar

    private var bottomBar: some View {
        HStack(spacing: Theme.Space.m) {
            Text(selectionText).font(.headline)
            Text(selectedSize.formattedBytes)
                .foregroundStyle(Theme.textSecondary)
                .numeric()
                .contentTransition(.numericText())
            Spacer()
            Button("Clear selection") {
                if mode == .uninstaller { checkedApps = [] } else { checkedOrphans = [] }
            }
            .buttonStyle(SoftButtonStyle())
            Button("Delete…") { confirmRemove = true }
                .buttonStyle(PrimaryButtonStyle(tint: Theme.danger))
        }
        .card(padding: Theme.Space.m)
    }

    // MARK: Data

    /// Apple's system apps in /System can't be removed, so we don't show them.
    private var userApps: [InstalledApp] { model.appsSnapshot.apps.filter(\.isUserInstalled) }

    private var visibleApps: [InstalledApp] {
        var list = userApps
        switch filter {
        case .all: break
        case .unused: list = list.filter(isUnused)
        case .withLeftovers: list = list.filter { !$0.leftovers.isEmpty }
        case .selected: list = list.filter { checkedApps.contains($0.id) }
        case .appStore: list = list.filter(isAppStore)
        case .otherStore: list = list.filter { !isAppStore($0) }
        case .vendor(let v): list = list.filter { vendor(of: $0) == v }
        }
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        if !q.isEmpty { list = list.filter { $0.name.lowercased().contains(q) } }
        switch sort {
        case .size: list.sort { $0.totalSize > $1.totalSize }
        case .name: list.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .lastUsed: list.sort { ($0.lastUsed ?? .distantPast) < ($1.lastUsed ?? .distantPast) }
        }
        return list
    }

    private var visibleOrphans: [OrphanLeftover] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        let list = model.appsSnapshot.orphans.filter { q.isEmpty || $0.bundleID.lowercased().contains(q) }
        return list.sorted { $0.size > $1.size }
    }

    private var listTitle: String {
        switch filter {
        case .all: return "All apps"
        case .unused: return "Unused"
        case .withLeftovers: return "With data and caches"
        case .selected: return "Selected"
        case .appStore: return "From App Store"
        case .otherStore: return "Not from App Store"
        case .vendor(let v): return v
        }
    }

    /// Not launched for half a year — a candidate for removal.
    private func isUnused(_ app: InstalledApp) -> Bool {
        guard let date = app.lastUsed else { return false }
        return date < Date().addingTimeInterval(-180 * 86_400)
    }

    private func isAppStore(_ app: InstalledApp) -> Bool {
        FileManager.default.fileExists(atPath: app.url.appendingPathComponent("Contents/_MASReceipt/receipt").path)
    }

    /// The developer is the second segment of the bundle ID: `com.google.Chrome` → Google.
    private func vendor(of app: InstalledApp) -> String {
        let parts = app.bundleID.split(separator: ".")
        guard parts.count >= 2 else { return "Other" }
        let raw = String(parts[1])
        let known = ["apple": "Apple", "google": "Google", "microsoft": "Microsoft", "jetbrains": "JetBrains",
                     "adobe": "Adobe", "tinyspeck": "Slack", "figma": "Figma", "mozilla": "Mozilla",
                     "docker": "Docker", "electron": "Electron", "github": "GitHub", "anthropic": "Anthropic",
                     "openai": "OpenAI", "hnc": "Discord", "spotify": "Spotify", "telegram": "Telegram",
                     "todesktop": "ToDesktop", "postmanlabs": "Postman", "macpaw": "MacPaw"]
        return known[raw.lowercased()] ?? raw.prefix(1).uppercased() + raw.dropFirst()
    }

    private var vendors: [(name: String, count: Int)] {
        let groups: [String: [InstalledApp]] = Dictionary(grouping: userApps, by: { vendor(of: $0) })
        var list: [(name: String, count: Int)] = []
        for (name, apps) in groups where apps.count > 1 {
            list.append((name: name, count: apps.count))
        }
        list.sort { a, b in
            if a.count != b.count { return a.count > b.count }
            return a.name < b.name
        }
        return Array(list.prefix(8))
    }

    private func subtitle(for app: InstalledApp) -> String {
        // Important things first: in a narrow window the tail of the line is cut off.
        var parts: [String] = []
        if !app.leftovers.isEmpty { parts.append("data \(app.leftoversSize.formattedBytes)") }
        if let date = app.lastUsed {
            parts.append("last used " + date.formatted(.relative(presentation: .named).locale(Locale.ui)))
        }
        if !app.version.isEmpty { parts.append(app.version) }
        return parts.joined(separator: " · ")
    }

    private func toggle(_ app: InstalledApp) {
        if checkedApps.contains(app.id) { checkedApps.remove(app.id) } else { checkedApps.insert(app.id) }
    }

    private func toggle(_ orphan: OrphanLeftover) {
        if checkedOrphans.contains(orphan.id) { checkedOrphans.remove(orphan.id) } else { checkedOrphans.insert(orphan.id) }
    }

    private var allVisibleChecked: Bool {
        mode == .uninstaller
            ? !visibleApps.isEmpty && visibleApps.allSatisfy { checkedApps.contains($0.id) }
            : !visibleOrphans.isEmpty && visibleOrphans.allSatisfy { checkedOrphans.contains($0.id) }
    }

    private func toggleAllVisible() {
        let on = !allVisibleChecked
        if mode == .uninstaller {
            let ids = Set(visibleApps.map(\.id))
            if on { checkedApps.formUnion(ids) } else { checkedApps.subtract(ids) }
        } else {
            let ids = Set(visibleOrphans.map(\.id))
            if on { checkedOrphans.formUnion(ids) } else { checkedOrphans.subtract(ids) }
        }
    }

    private var pickedApps: [InstalledApp] { userApps.filter { checkedApps.contains($0.id) } }
    private var pickedOrphans: [OrphanLeftover] { model.appsSnapshot.orphans.filter { checkedOrphans.contains($0.id) } }
    private var checkedOrphansSize: Int64 { pickedOrphans.reduce(0) { $0 + $1.size } }

    private var selectedCount: Int { mode == .uninstaller ? pickedApps.count : pickedOrphans.count }
    private var selectedSize: Int64 {
        mode == .uninstaller ? pickedApps.reduce(0) { $0 + $1.totalSize } : checkedOrphansSize
    }

    private var selectionText: String {
        guard selectedCount > 0 else { return "Nothing selected" }
        return mode == .uninstaller
            ? "\(plural(selectedCount, "app", "apps")) selected"
            : "\(plural(selectedCount, "leftover", "leftovers")) selected"
    }

    private var confirmTitle: String {
        mode == .uninstaller ? "Uninstall selected apps?" : "Remove selected leftovers?"
    }

    private var confirmMessage: String {
        if mode == .uninstaller {
            let names = pickedApps.prefix(5).map(\.name).joined(separator: ", ")
            let data = pickedApps.reduce(Int64(0)) { $0 + $1.leftoversSize }
            let more = pickedApps.count > 5 ? " and \(pickedApps.count - 5) more" : ""
            return "\(names)\(more) · \(selectedSize.formattedBytes)\nAlong with the apps' own settings, caches and data: \(data.formattedBytes). Everything goes to the Trash."
        }
        return "\(plural(pickedOrphans.count, "leftover", "leftovers")) · \(selectedSize.formattedBytes)\nIf the app is installed again, its settings will be gone."
    }

    private func removeChecked() {
        if mode == .uninstaller {
            model.uninstall(pickedApps, includingLeftovers: true)
            checkedApps = []
        } else {
            model.removeOrphans(pickedOrphans)
            checkedOrphans = []
        }
    }
}

/// Checkbox: a rounded square with a white mark.
private struct CheckMark: View {
    var on: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(on ? Theme.accent : Color.white.opacity(0.06))
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(on ? Color.clear : Color.white.opacity(0.28), lineWidth: 1)
                if on {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: 18, height: 18)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(on ? "Deselect" : "Select")
        .animation(Theme.Motion.snappy, value: on)
    }
}
