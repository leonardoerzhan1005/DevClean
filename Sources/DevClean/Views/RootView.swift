import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.isSnapshotRendering) private var isSnapshot
    @State private var confirmClean = false
    /// Sections where "Scan" was already clicked this launch (or the scan
    /// came from somewhere else) — they no longer need the start screen.
    @State private var startedSections: Set<AppSection> = []

    private static let devSections: Set<AppSection> = [.projects, .findings, .caches, .simulators, .git]

    private var showsIntro: Bool {
        let s = model.section
        if isSnapshot && !CommandLine.arguments.contains("--intro") { return false }
        return AppModel.introSections.contains(s)
            && !startedSections.contains(s)
            && !model.isBusy(for: s)
    }

    var body: some View {
        HStack(spacing: 0) {
            SidebarView()
            ZStack(alignment: .bottom) {
                // The section slides in from below and fades in; the outgoing one only fades,
                // so the two motions don't overlap.
                content
                    .id("\(model.section.rawValue)-\(showsIntro)")
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .offset(y: 12)),
                        removal: .opacity))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .animation(Theme.Motion.gentle, value: model.section)
                if model.selectedCount > 0 && !model.isCleaning {
                    selectionBar
                        .padding(Theme.Space.l)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                if model.isCleaning {
                    cleaningBar
                        .padding(Theme.Space.l)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.34, dampingFraction: 0.85), value: model.selectedCount)
            .animation(.spring(response: 0.34, dampingFraction: 0.85), value: model.isCleaning)
        }
        // Tabular digits app-wide: sizes in columns must not drift out of
        // alignment, and a value must not twitch when it updates.
        .monospacedDigit()
        .background(CanvasBackground(section: model.section))
        .confirmationDialog("Clean up selected items?", isPresented: $confirmClean) {
            Button(model.settings.moveToTrash ? "Move to Trash" : "Delete permanently",
                   role: .destructive) { model.cleanSelected() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(plural(model.selectedCount, "item", "items")) · \(model.selectedSize.formattedBytes)\n" +
                 (model.settings.moveToTrash
                  ? "Everything goes to the Trash — you can restore it."
                  : "Deletion can't be undone."))
        }
        // A scan started from anywhere removes the start screens from the
        // sections it fills.
        .onChange(of: model.isScanning) { _, on in if on { startedSections.formUnion(Self.devSections) } }
        .onChange(of: model.isLoadingMap) { _, on in if on { startedSections.insert(.diskMap) } }
        .onChange(of: model.isScanningBigFiles) { _, on in if on { startedSections.insert(.bigFiles) } }
        .onChange(of: model.isScanningApps) { _, on in if on { startedSections.insert(.apps) } }
        .onChange(of: model.isScanningSystem) { _, on in if on { startedSections.insert(.system) } }
        .sheet(item: $model.outcome) { outcome in
            CleanupResultView(outcome: outcome)
        }
        .onAppear {
            // `DevClean --autoscan` — start a scan right away, without a click.
            // Needed to sample the main thread while it works.
            if CommandLine.arguments.contains("--autoscan") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { model.scan() }
            }
            // `DevClean --repo=path` — open a specific working copy
            // in the client without waiting for a scan: the client needs the
            // project list only for picking, and the path is already known here.
            if let argument = CommandLine.arguments.first(where: { $0.hasPrefix("--repo=") }) {
                let url = URL(fileURLWithPath: String(argument.dropFirst("--repo=".count)))
                model.openRepo(DevProject(url: url, name: url.lastPathComponent))
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if showsIntro {
            let section = model.section
            SectionIntro(section: section,
                         start: {
                             withAnimation(Theme.Motion.gentle) { _ = startedSections.insert(section) }
                             model.startScan(for: section)
                         },
                         skip: model.hasResults(for: section) ? {
                             withAnimation(Theme.Motion.gentle) { _ = startedSections.insert(section) }
                         } : nil)
        } else {
            sectionContent
        }
    }

    @ViewBuilder
    private var sectionContent: some View {
        switch model.section {
        case .dashboard:  DashboardView()
        case .activity:   ActivityView()
        case .projects:   ProjectsView()
        case .findings:   FindingsView()
        case .caches:     CachesView()
        case .simulators: SimulatorsView()
        case .git:        GitHealthView()
        case .repo:       RepoView()
        case .diskMap:    DiskMapView()
        case .bigFiles:   BigFilesView()
        case .apps:       AppsView()
        case .system:     SystemJunkView()
        case .settings:   SettingsView()
        }
    }

    private var selectionBar: some View {
        HStack(spacing: Theme.Space.m) {
            IconTile(symbol: "trash.fill", color: Theme.accent, size: 30, filled: true)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(plural(model.selectedCount, "item", "items")) selected")
                    .font(Theme.Typo.body.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(model.settings.moveToTrash ? "Goes to the Trash" : "Will be deleted permanently")
                    .font(Theme.Typo.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            Text(model.selectedSize.formattedBytes)
                .font(Theme.Typo.metric(17))
                .foregroundStyle(Theme.textPrimary)
                .numeric()
                .contentTransition(.numericText())
                .animation(Theme.Motion.snappy, value: model.selectedSize)
            Button("Deselect") { model.clearSelection() }
                .buttonStyle(SoftButtonStyle())
            Button("Clean up") { confirmClean = true }
                .buttonStyle(PrimaryButtonStyle(tint: model.settings.moveToTrash ? nil : Theme.danger))
        }
        .padding(.horizontal, Theme.Space.l)
        .padding(.vertical, Theme.Space.m)
        .background(floatingBarBackground)
    }

    private var cleaningBar: some View {
        HStack(spacing: Theme.Space.m) {
            ProgressView().controlSize(.small)
            VStack(alignment: .leading, spacing: 1) {
                Text("Freeing up space")
                    .font(Theme.Typo.body.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(model.cleanStatus)
                    .font(Theme.Typo.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            Spacer()
        }
        .padding(.horizontal, Theme.Space.l)
        .padding(.vertical, Theme.Space.m)
        .background(floatingBarBackground)
    }

    /// The floating bar sits on top of the content, so the material here is denser
    /// than a card's: text underneath would show through ultraThin.
    private var floatingBarBackground: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.l, style: .continuous)
        return shape
            .fill(Theme.sheet.opacity(0.94))
            .overlay(shape.strokeBorder(Theme.glassEdge, lineWidth: 1))
            .shadow(color: .black.opacity(0.28), radius: 24, y: 10)
    }
}

// MARK: - Sidebar

struct SidebarView: View {
    @EnvironmentObject private var model: AppModel
    @Namespace private var selection
    /// Collapsed sidebar — a column of icons, like the result screens of
    /// the big cleaners: the content gets almost the full window width.
    @AppStorage("sidebarCollapsed") private var storedCollapsed = false

    /// `--sidebar=collapsed` / `--sidebar=expanded` — for screenshots.
    private var collapsed: Bool {
        if let arg = CommandLine.arguments.first(where: { $0.hasPrefix("--sidebar=") }) {
            return arg == "--sidebar=collapsed"
        }
        // During a scan the sidebar collapses to icons by itself — the screen needs
        // the full width for the stage tiles, like in the big cleaners.
        return storedCollapsed || model.isScanning
    }

    private func toggle() {
        withAnimation(Theme.Motion.gentle) { storedCollapsed.toggle() }
    }

    var body: some View {
        VStack(alignment: collapsed ? .center : .leading, spacing: 0) {
            if collapsed {
                Button(action: toggle) { logo }
                    .buttonStyle(.plain)
                    .help("Expand sidebar (⌃⌘S)")
                    .padding(.top, Theme.Space.xxl + Theme.Space.s)
                    .padding(.bottom, Theme.Space.xl)
            } else {
            HStack(spacing: Theme.Space.m) {
                logo

                VStack(alignment: .leading, spacing: 0) {
                    Text("DevClean")
                        .font(Theme.Typo.section.weight(.bold))
                        .fixedSize()
                        .foregroundStyle(Theme.textPrimary)
                    Text("tidy dev folders")
                        .font(Theme.Typo.caption)
                        .lineLimit(1)
                        .foregroundStyle(Theme.textTertiary)
                }
                Spacer(minLength: 0)
                Button(action: toggle) {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.textTertiary)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Collapse sidebar (⌃⌘S)")
            }
            .padding(.horizontal, Theme.Space.l)
            .padding(.top, Theme.Space.xxl)
            .padding(.bottom, Theme.Space.xl)
            }

            AdaptiveScrollView {
                VStack(spacing: Theme.Space.xs - 1) {
                    row(.dashboard)
                    row(.activity)
                    groupLabel("Development")
                    ForEach(AppSection.developerGroup) { row($0) }
                    groupLabel("System")
                    ForEach(AppSection.systemGroup) { row($0) }
                    groupLabel("")
                    row(.settings)
                }
                .padding(.horizontal, collapsed ? Theme.Space.m : Theme.Space.s)
            }
            .scrollIndicators(.never)

            Spacer()

            if collapsed {
                compactScanButton
                    .padding(.bottom, Theme.Space.l)
            } else {
                scanBox
                    .padding(Theme.Space.s)
            }
        }
        .frame(width: collapsed ? 76 : 236)
        // The sidebar is frosted glass over the window's shared gradient: the canvas
        // color comes through muted, so it reads as a layer,
        // not as a second fill next to the first.
        .background(
            // The sidebar is the same window gradient, slightly darkened.
            LinearGradient(colors: [Color.black.opacity(0.22), Color.black.opacity(0.08)],
                           startPoint: .leading, endPoint: .trailing)
            .ignoresSafeArea()
        )
        // A hairline on the right holds the sidebar's edge when a light
        // part of the gradient ends up under it.
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(Color.white.opacity(0.06))
                .frame(width: 1)
                .ignoresSafeArea()
        }
    }

    private func row(_ item: AppSection) -> some View {
        SidebarRow(section: item,
                   isSelected: model.section == item,
                   badge: badge(for: item),
                   collapsed: collapsed,
                   namespace: selection) {
            withAnimation(Theme.Motion.snappy) { model.section = item }
        }
    }

    @ViewBuilder
    private func groupLabel(_ title: String) -> some View {
        if collapsed {
            // In the icon column the group label is a short dash.
            Capsule()
                .fill(Color.white.opacity(0.14))
                .frame(width: 22, height: 2)
                .padding(.vertical, Theme.Space.s + 2)
        } else {
        HStack {
            Text(title.uppercased())
                .font(Theme.Typo.caption.weight(.bold))
                .foregroundStyle(Theme.textTertiary)
                .kerning(0.7)
            Spacer()
        }
        .padding(.horizontal, Theme.Space.s + 2)
        .padding(.top, Theme.Space.m)
        .padding(.bottom, Theme.Space.xs - 1)
        }
    }

    private var logo: some View {
        BrandMark(size: 34)
    }

    /// Scan in the collapsed sidebar: a round button, during a scan — a progress ring.
    private var compactScanButton: some View {
        Button {
            if !model.isScanning { model.scan() }
        } label: {
            ZStack {
                Circle().fill(Color.white.opacity(0.12))
                Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
                if model.isScanning {
                    Circle()
                        .trim(from: 0, to: max(0.02, model.overallFraction))
                        .stroke(Theme.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .padding(3)
                    Text("\(Int(model.overallFraction * 100))")
                        .font(Theme.Typo.metric(11))
                        .foregroundStyle(.white)
                        .numeric()
                } else {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: 40, height: 40)
        }
        .buttonStyle(.plain)
        .help(model.isScanning ? "Scanning" : (model.hasScannedOnce ? "Rescan (⌘R)" : "Scan (⌘R)"))
    }

    private func badge(for section: AppSection) -> String? {
        switch section {
        case .projects:
            let n = model.projects.filter { $0.junkSize > 0 }.count
            return n > 0 ? "\(n)" : nil
        case .findings:
            let n = model.findingsCount
            return n > 0 ? "\(n)" : nil
        case .git:
            let n = model.projectsAtRisk.count
            return n > 0 ? "\(n)" : nil
        case .simulators:
            let n = model.simulators.unavailable.count
            return n > 0 ? "\(n)" : nil
        case .apps:
            let n = model.appsSnapshot.orphans.count
            return n > 0 ? "\(n)" : nil
        default:
            return nil
        }
    }

    private var scanBox: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            if model.isScanning {
                HStack(spacing: Theme.Space.s) {
                    ProgressView().controlSize(.small)
                    Text("Scanning")
                        .font(Theme.Typo.secondary.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Text("\(Int(model.overallFraction * 100))%")
                        .font(Theme.Typo.metric(11))
                        .foregroundStyle(Theme.accent)
                        .numeric()
                }
                ProgressView(value: model.overallFraction)
                    .progressViewStyle(.linear)
                    .tint(Theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(model.stages) { stage in
                        HStack(spacing: Theme.Space.xs + 1) {
                            Image(systemName: stage.state == .done ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 8))
                                .foregroundStyle(stage.state == .done ? Theme.good
                                                 : (stage.state == .running ? Theme.accent : Theme.textTertiary))
                            Text(stage.title)
                                .font(Theme.Typo.caption.weight(.regular))
                                .foregroundStyle(stage.state == .waiting ? Theme.textTertiary : Theme.textSecondary)
                                .lineLimit(1)
                        }
                    }
                }
                Button("Show details") { model.section = .dashboard }
                    .buttonStyle(SoftButtonStyle())
            } else {
                Button {
                    model.scan()
                } label: {
                    HStack(spacing: Theme.Space.xs + 2) {
                        Image(systemName: "arrow.clockwise")
                        Text(model.hasScannedOnce ? "Rescan" : "Scan")
                    }
                    .frame(maxWidth: .infinity)
                }
                // The screen's primary action is the round button at bottom center.
                // A quiet button is enough here, otherwise the screen has two primaries.
                .buttonStyle(SoftButtonStyle(tint: Theme.textPrimary))

                if let last = model.lastScan {
                    Text("Updated \(last.formatted(date: .omitted, time: .shortened))")
                        .font(Theme.Typo.caption.weight(.regular))
                        .foregroundStyle(Theme.textTertiary)
                        .numeric()
                }
            }
        }
        // Only the progress block needs a backing; the "Scan" button is
        // glass itself, and inside another plate it looked doubled.
        .padding(model.isScanning ? Theme.Space.m : 0)
        .background { if model.isScanning { GlassPanel(radius: Theme.Radius.m) } }
    }
}

struct SidebarRow: View {
    var section: AppSection
    var isSelected: Bool
    var badge: String?
    var collapsed: Bool = false
    var namespace: Namespace.ID
    var action: () -> Void

    @State private var hovering = false

    var body: some View {
        let color = Theme.sectionColor(section)
        Button(action: action) {
            HStack(spacing: Theme.Space.m - 2) {
                // Tiles from the icon pack: the selected section is blue, the rest gray.
                SectionIcon(section: section, selected: isSelected, size: collapsed ? 30 : 26)
                    .overlay(alignment: .topTrailing) {
                        // In the icon column the number doesn't fit — a dot remains.
                        if collapsed, badge != nil {
                            Circle()
                                .fill(Color.white)
                                .frame(width: 9, height: 9)
                                .overlay(Circle().strokeBorder(color, lineWidth: 2))

                                .offset(x: 4, y: -4)
                        }
                    }
                if !collapsed {
                Text(section.title)
                    .font(Theme.Typo.row.weight(isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? Theme.textPrimary : Theme.textSecondary)
                Spacer(minLength: 0)
                if let badge {
                    Text(badge)
                        .font(Theme.Typo.caption.weight(.bold))
                        .foregroundStyle(isSelected ? color : Theme.textSecondary)
                        .numeric()
                        .contentTransition(.numericText())
                        .animation(Theme.Motion.snappy, value: badge)
                        .padding(.horizontal, Theme.Space.xs + 2)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(isSelected ? color.opacity(0.18)
                                                              : Theme.textTertiary.opacity(0.18)))
                }
                }
            }
            .padding(.horizontal, collapsed ? Theme.Space.s : Theme.Space.s + 1)
            .padding(.vertical, collapsed ? Theme.Space.s : Theme.Space.s - 1)
            .background {
                // One selection plate for the whole sidebar, and it moves between
                // rows — instead of fading in one and flashing in another.
                if isSelected {
                    RoundedRectangle(cornerRadius: Theme.Radius.s, style: .continuous)
                        .fill(Color.white.opacity(0.07))
                        .matchedGeometryEffect(id: "sidebar.selection", in: namespace)
                } else {
                    RoundedRectangle(cornerRadius: Theme.Radius.s, style: .continuous)
                        .fill(Color.white.opacity(hovering ? 0.04 : 0))
                }
            }
            .animation(Theme.Motion.quick, value: hovering)
        }
        .buttonStyle(.plain)
        // No .focusable(): on macOS a mouse click must not leave a focus
        // ring, yet that is exactly how SwiftUI set one — a thick accent
        // outline hung around the row, fighting the section selection.
        // Keyboard navigation between sections lives in the menu: ⌘1…⌘9 and ⌘,.
        .onHover { hovering = $0 }
        .help(collapsed ? section.title : "")
        .accessibilityLabel(section.title)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - Cleanup result

struct CleanupResultView: View {
    @Environment(\.dismiss) private var dismiss
    var outcome: CleanupOutcome

    var body: some View {
        VStack(spacing: Theme.Space.l) {
            let ok = outcome.failures.isEmpty
            let tone = ok ? Theme.good : Theme.warn
            ZStack {
                Circle().fill(tone.opacity(0.15))
                Circle().strokeBorder(tone.opacity(0.35), lineWidth: 1)
                Image(systemName: ok ? "checkmark" : "exclamationmark.triangle")
                    .font(Theme.Typo.metric(26))
                    .foregroundStyle(tone)
            }
            .frame(width: 64, height: 64)
            .glow(tone, radius: 18, opacity: 0.35)

            Text("Freed up \(outcome.freed.formattedBytes)")
                .font(Theme.Typo.metric(20))
                .foregroundStyle(Theme.textPrimary)
                .numeric()
            Text("\(plural(outcome.removed, "item deleted", "items deleted"))" +
                 (outcome.movedToTrash ? " · all in the Trash, can be restored" : " · can't be restored"))
                .font(Theme.Typo.body)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)

            if !outcome.failures.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.Space.xs) {
                        ForEach(outcome.failures.prefix(12), id: \.self) { failure in
                            Text(failure)
                                .font(Theme.Typo.mono)
                                .foregroundStyle(Theme.danger)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .frame(maxHeight: 120)
                .card(padding: Theme.Space.m)
            }

            Button("Done") { dismiss() }
                .buttonStyle(PrimaryButtonStyle())
        }
        .padding(Theme.Space.xl)
        .frame(width: 400)
        .background(Theme.sheet)
    }
}
