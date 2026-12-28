import SwiftUI

struct DashboardView: View {
    @EnvironmentObject private var model: AppModel
    @State private var confirmQuick = false

    var body: some View {
        ZStack(alignment: .bottom) {
            // During a scan a live haze drifts under the mosaic glass.
            if model.isScanning {
                // The background breathes haze anyway; during a scan it is brighter.
                EmptyView()
                    .ignoresSafeArea()
                    .transition(.opacity.animation(.easeInOut(duration: 0.8)))
            }
            AdaptiveScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.xl) {
                    if model.hasScannedOnce || model.isScanning { headline }

                    // `--orbs` — a showcase of the 3D icons, for checking rendering.
                    if CommandLine.arguments.contains("--orbs") {
                        OrbGallery()
                    } else if model.isScanning {
                        // "Stop" and overall progress are inside the mosaic,
                        // next to the bar: nothing overlaps the cards.
                        ScanMosaic()
                    } else if !model.hasScannedOnce {
                        WelcomeHero()
                            .frame(minHeight: 420)
                    } else {
                        resultCards
                        DiskStrip(volume: model.volume, reclaimable: model.reclaimableTotal)
                            .appear(index: 5)
                        diskCard.appear(index: 5)
                        if !model.isScanning { alerts.appear(index: 6) }
                        biggestOffenders.appear(index: 7)
                    }
                }
                .padding(.horizontal, Theme.Space.xl)
                .padding(.top, Theme.Space.xl)
                .padding(.bottom, Theme.Space.xl)
            }

        }
        .confirmationDialog("Run quick cleanup?", isPresented: $confirmQuick) {
            Button(model.settings.moveToTrash ? "Move to Trash" : "Delete permanently",
                   role: .destructive) { model.quickClean() }
            Button("Show what will be removed") {
                model.selectRecommended()
                model.section = .projects
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(plural(model.recommendedTargets.count, "item", "items")) · \(model.recommendedSize.formattedBytes).\nAll of them come back by installing dependencies or rebuilding.")
        }
    }

    // MARK: Headline and primary action

    /// The total goes into the headline — like the result screens of the big
    /// cleaners: first the number it was all for, then the breakdown.
    private var headline: some View {
        VStack(spacing: Theme.Space.xs + 2) {
            Text(headlineText)
                .font(Theme.Typo.display)
                .foregroundStyle(Theme.textPrimary)
                .numeric()
                .contentTransition(.numericText())
                .animation(Theme.Motion.gentle, value: model.reclaimableTotal)
                .multilineTextAlignment(.center)
            // During a scan the mosaic itself shows the stage and path — repeating
            // them here left a dangling "Docker —" while the path was empty.
            Text(model.isScanning
                 ? "Disk “\(model.volume.name)” · nothing is deleted, only measured"
                 : "Disk “\(model.volume.name)” · \(model.volume.used.formattedBytes) of \(model.volume.total.formattedBytes) used")
                .font(Theme.Typo.body)
                .foregroundStyle(Theme.textSecondary)
                .numeric()
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, Theme.Space.xs)
    }

    private var headlineText: String {
        if model.isScanning { return "Looking at what's on your disk…" }
        guard model.hasScannedOnce else { return "Let's see what's filling your disk" }
        guard model.reclaimableTotal > 0 else { return "All clean — nothing to free up" }
        return "Found \(model.reclaimableTotal.formattedBytes) you can free up"
    }

    // MARK: Result cards

    /// Five cards: three on top, two wider ones below. Built like `DiskStrip`:
    /// a system icon, a title, a number and a bar with the real share.
    private var resultCards: some View {
        let projectsSize = model.projects.reduce(Int64(0)) { $0 + $1.totalSize }
        let brokenCount = model.simulators.unavailable.count
        let riskCount = model.projectsAtRisk.count
        return VStack(spacing: Theme.Space.l) {
            HStack(spacing: Theme.Space.l) {
                ResultCard(order: 0, title: "Project junk",
                           value: model.projectJunkTotal.formattedBytes,
                           caption: "to clean up",
                           total: "of \(projectsSize.formattedBytes)",
                           fraction: share(model.projectJunkTotal, of: projectsSize),
                           symbol: "folder.fill", icon: "FullTrashIcon",
                           actionTitle: model.projectJunkTotal > 0 ? "Show" : nil,
                           section: .projects)
                ResultCard(order: 1, title: "Tool caches",
                           value: model.deletableCachesTotal.formattedBytes,
                           caption: "can be removed",
                           total: "of \(model.cachesTotal.formattedBytes)",
                           fraction: share(model.deletableCachesTotal, of: model.cachesTotal),
                           symbol: "shippingbox.fill", icon: "UtilitiesFolder",
                           actionTitle: model.deletableCachesTotal > 0 ? "Show" : nil,
                           section: .caches)
                ResultCard(order: 2, title: "Simulators",
                           value: model.simulatorsTotal.formattedBytes,
                           caption: brokenCount == 0 ? "taken by runtime images" : "\(brokenCount) unavailable",
                           total: "of \(model.volume.used.formattedBytes) used",
                           fraction: share(model.simulatorsTotal, of: model.volume.used),
                           symbol: "iphone.gen3", icon: "com.apple.iphone-x-1",
                           actionTitle: model.simulatorsTotal > 0 ? "Show" : nil,
                           section: .simulators)
            }
            HStack(spacing: Theme.Space.l) {
                ResultCard(order: 3, title: "Findings",
                           value: model.findingsCount > 0
                                ? model.findingsPotential.formattedBytes
                                : "Nothing extra",
                           caption: model.findingsCount > 0
                                ? plural(model.findingsCount, "finding", "findings")
                                : "no copies or archives found",
                           total: model.findingsCount > 0 ? "of \(projectsSize.formattedBytes)" : nil,
                           fraction: share(model.findingsPotential, of: projectsSize),
                           symbol: "lightbulb.fill", icon: "MultipleItemsIcon",
                           actionTitle: model.findingsCount > 0 ? "Review" : nil,
                           section: .findings)
                ResultCard(order: 4, title: "Git Health",
                           value: riskCount == 0
                                ? "All under control"
                                : plural(riskCount, "project", "projects"),
                           caption: riskCount == 0
                                ? "code is committed everywhere"
                                : "no git, no remote, or uncommitted changes",
                           total: riskCount == 0 ? nil : "of \(model.projects.count)",
                           fraction: share(Int64(riskCount), of: Int64(model.projects.count)),
                           symbol: "arrow.triangle.branch", icon: "GenericNetworkIcon",
                           actionTitle: riskCount == 0 ? nil : "Review",
                           section: .git)
            }
        }
    }

    private func share(_ part: Int64, of whole: Int64) -> Double {
        whole > 0 ? min(1, max(0, Double(part) / Double(whole))) : 0
    }

    /// "Clean up · 15.83 GB" — a glass capsule; during cleanup the same
    /// capsule shows "Cleaning… 40%" and fills with ice.
    private var cleanButton: some View {
        let cleaning = model.isCleaning
        let enabled = !cleaning && model.recommendedSize > 0
        return Button { confirmQuick = true } label: {
            HStack(spacing: Theme.Space.s) {
                Image(systemName: "sparkles")
                    .font(.system(size: 13, weight: .semibold))
                Text(cleaning ? "Cleaning…" : "Clean up")
                Text(cleaning ? "\(Int(model.cleanFraction * 100))%" : model.recommendedSize.formattedBytes)
                    .foregroundStyle(Color.white.opacity(0.75))
                    .numeric()
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, Theme.Space.l)
            .padding(.vertical, Theme.Space.s)
            .background {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.accent)
                        if cleaning {
                            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.18))
                                .frame(width: geo.size.width * model.cleanFraction)
                                .animation(Theme.Motion.gentle, value: model.cleanFraction)
                        }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled || cleaning ? 1 : 0.5)
        .accessibilityLabel(cleaning ? "Cleanup in progress" : "Clean up \(model.recommendedSize.formattedBytes)")
    }

    // MARK: What can be freed up

    /// Ring and breakdown: what the reclaimable space is made of.
    /// Disk fullness itself is in `DiskStrip` above this card.
    private var diskCard: some View {
        HStack(alignment: .top, spacing: Theme.Space.xl) {
            TickRing(segments: reclaimSegments,
                     title: model.reclaimableTotal.formattedBytes,
                     caption: "can be freed up")
                .frame(width: 160, height: 160)

            VStack(alignment: .leading, spacing: Theme.Space.l) {
                // The primary action lives in the card it belongs to,
                // instead of floating over the screen and covering text.
                HStack(alignment: .center) {
                    Text("What can be freed up")
                        .font(Theme.Typo.section)
                        .foregroundStyle(Theme.textPrimary)
                    Spacer(minLength: Theme.Space.l)
                    cleanButton
                }

                // Blue rows count toward the number inside the ring, gray ones don't:
                // working simulators and Docker are cleaned separately.
                VStack(spacing: Theme.Space.m) {
                    breakdownRow("Dependencies and builds in projects", model.projectJunkTotal,
                                 Self.projectsColor, "FullTrashIcon", "folder.fill")
                    breakdownRow("Global tool caches", model.deletableCachesTotal,
                                 Self.cachesColor, "UtilitiesFolder", "shippingbox.fill")
                    if model.systemJunkTotal > 0 {
                        breakdownRow("System junk", model.systemJunkTotal,
                                     Self.otherColor, "LibraryFolderIcon", "trash.fill")
                    }
                    breakdownRow("Simulators and emulators", model.simulatorsTotal,
                                 Self.outsideColor, "com.apple.iphone-x-1", "iphone.gen3")
                    if model.docker.state == .ready {
                        breakdownRow("Docker — reclaimable from inside", model.docker.reclaimable,
                                     Self.outsideColor, "KEXT", "shippingbox.and.arrow.backward.fill")
                    }
                }

                Text(quickCleanCaption)
                    .font(Theme.Typo.caption.weight(.regular))
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .card(padding: Theme.Space.xl)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// The button always offers less than the ring. Without saying why,
    /// a several-fold difference looks like a bug.
    private var quickCleanCaption: String {
        let rest = model.reclaimableTotal - model.recommendedSize
        let base = model.settings.includeActiveProjectsInQuickClean
            ? "Affects all projects, including active ones."
            : "Takes only projects not opened for 2+ months and caches that rebuild on their own."
        guard rest > 0 else { return base }
        return base + " The other \(rest.formattedBytes) would have to be downloaded again; select it manually in the sections."
    }

    private static let projectsColor = Theme.accent
    private static let cachesColor = Color.hex(0x8DB8FF)
    private static let otherColor = Color.hex(0x4B5FA8)
    private static let outsideColor = Color.primary.opacity(0.5)

    /// What `reclaimableTotal` is made of, as shares of itself.
    private var reclaimSegments: [TickSegment] {
        let total = model.reclaimableTotal
        return [
            TickSegment(share: share(model.projectJunkTotal, of: total), color: Self.projectsColor),
            TickSegment(share: share(model.deletableCachesTotal, of: total), color: Self.cachesColor),
            TickSegment(share: share(model.unavailableSimTotal + model.systemJunkTotal, of: total),
                        color: Self.otherColor),
        ]
    }

    /// The largest breakdown row: the other bars are scaled against it.
    private var breakdownMax: Int64 {
        max(model.projectJunkTotal, model.deletableCachesTotal, model.systemJunkTotal, model.simulatorsTotal,
            model.docker.state == .ready ? model.docker.reclaimable : 0)
    }

    private func breakdownRow(_ title: String, _ value: Int64, _ color: Color,
                              _ icon: String, _ symbol: String) -> some View {
        HStack(spacing: Theme.Space.m) {
            SystemIcon(name: icon, fallback: symbol, size: 26)
                .accessibilityHidden(true)
            Text(title)
                .font(Theme.Typo.body)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .frame(width: 220, alignment: .leading)
            TickBar(segments: [TickSegment(share: share(value, of: breakdownMax), color: color)])
                .frame(height: 10)
            Text(value.formattedBytes)
                .font(Theme.Typo.metric(12.5))
                .foregroundStyle(Theme.textPrimary)
                .numeric()
                .contentTransition(.numericText())
                .animation(Theme.Motion.gentle, value: value)
                .frame(width: 72, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Alerts

    private var alerts: some View {
        Group {
            let items = alertItems
            if !items.isEmpty {
                PanelList(title: "Needs attention", items: items) { item in
                    PanelRow(action: { withAnimation(Theme.Motion.snappy) { model.section = item.section } }) {
                        HStack(spacing: Theme.Space.m) {
                            IconTile(symbol: item.symbol, color: item.color, size: 30)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.title)
                                    .font(Theme.Typo.row)
                                    .foregroundStyle(Theme.textPrimary)
                                Text(item.detail)
                                    .font(Theme.Typo.secondary)
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(Theme.textTertiary)
                        }
                    }
                }
            }
        }
    }

    private struct AlertItem: Identifiable {
        var id: String { title }
        var title: String
        var detail: String
        var symbol: String
        var color: Color
        var section: AppSection
    }

    private var alertItems: [AlertItem] {
        var items: [AlertItem] = []
        if !model.projectsWithoutGit.isEmpty {
            items.append(AlertItem(
                title: "\(plural(model.projectsWithoutGit.count, "project", "projects")) without git",
                detail: "The code isn't committed anywhere — one careless command and it's gone",
                symbol: "xmark.seal.fill", color: Theme.danger, section: .git))
        }
        if !model.projectsWithoutRemote.isEmpty {
            items.append(AlertItem(
                title: "\(plural(model.projectsWithoutRemote.count, "repository", "repositories")) without a remote",
                detail: "Only on this Mac — worth publishing",
                symbol: "icloud.slash.fill", color: Theme.warn, section: .git))
        }
        if !model.projectsDirty.isEmpty {
            items.append(AlertItem(
                title: "\(plural(model.projectsDirty.count, "project", "projects")) with uncommitted changes",
                detail: "Better to commit before cleaning up",
                symbol: "pencil.circle.fill", color: Theme.warn, section: .git))
        }
        let dockerSlack = model.docker.diskImageSize - model.docker.totalUsage
        if model.docker.state == .ready && (model.docker.reclaimable > (1 << 30) || dockerSlack > (5 << 30)) {
            items.append(AlertItem(
                title: "Docker takes up \(model.docker.diskImageSize.formattedBytes)",
                detail: model.docker.reclaimable > (1 << 30)
                    ? "\(model.docker.reclaimable.formattedBytes) can be freed up inside — images and build cache"
                    : "The disk image is bloated: only \(model.docker.totalUsage.formattedBytes) is used inside",
                symbol: "shippingbox.and.arrow.backward.fill", color: Theme.teal, section: .caches))
        }
        return items
    }

    // MARK: Top projects

    private var biggestOffenders: some View {
        Group {
            let top = Array(model.projects.filter { $0.junkSize > 0 }
                .sorted { $0.cleanScore > $1.cleanScore }.prefix(5))
            if !top.isEmpty {
                PanelList(
                    title: "What to clean up first",
                    trailing: AnyView(
                        Button("All projects") {
                            withAnimation(Theme.Motion.snappy) { model.section = .projects }
                        }
                        .buttonStyle(SoftButtonStyle())
                    ),
                    items: top
                ) { project in
                    ProjectCompactRow(project: project)
                }
            }
        }
    }
}

/// Section tile in the same form as `DiskStrip`: an icon with a title, a number and a tick bar.
struct ResultCard: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var order: Int
    var title: String
    var value: String
    var caption: String
    /// What the share is counted from: "of 45 GB".
    var total: String?
    var fraction: Double
    var symbol: String
    /// System icon name (see `SystemIcon`).
    var icon: String
    /// `nil` — nowhere to go, no button.
    var actionTitle: String?
    var section: AppSection

    @State private var hovering = false

    private var interactive: Bool { actionTitle != nil }

    private func header(compact: Bool) -> some View {
        HStack(spacing: compact ? Theme.Space.s : Theme.Space.m) {
            SystemIcon(name: icon, fallback: symbol)
                .scaleEffect(hovering && !reduceMotion ? 1.06 : 1)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.headline)
                Text(caption).font(.callout).foregroundStyle(Theme.textSecondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .layoutPriority(1)
            Spacer(minLength: 0)
            if let actionTitle {
                if compact {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.textTertiary)
                } else {
                    Button(actionTitle) {
                        withAnimation(Theme.Motion.snappy) { model.section = section }
                    }
                    .buttonStyle(SoftButtonStyle())
                    .fixedSize()
                }
            }
        }
    }

    var body: some View {
        let rshape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            // In a narrow window the button would eat the title: a chevron replaces it,
            // the whole card is clickable anyway.
            ViewThatFits(in: .horizontal) {
                header(compact: false)
                header(compact: true)
            }
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                Text(value)
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.white)
                    .numeric()
                    .contentTransition(.numericText())
                    .layoutPriority(1)
                if let total {
                    Text(total).font(.callout).foregroundStyle(Theme.textSecondary).numeric()
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.top, Theme.Space.s)
            TickBar(segments: [TickSegment(share: fraction, color: Theme.accent)])
                .frame(height: 14)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(Theme.Space.l)
        .background(
            ZStack {
                Theme.card
                Color.white.opacity(hovering ? 0.03 : 0)
            }
        )
        .clipShape(rshape)
        .overlay(rshape.strokeBorder(Theme.stroke, lineWidth: 1))
        .contentShape(rshape)
        .onTapGesture {
            guard interactive else { return }
            withAnimation(Theme.Motion.snappy) { model.section = section }
        }
        .onHover { hovering = $0 && interactive }
        .animation(Theme.Motion.snappy, value: hovering)
        .appear(index: order)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title): \(value) \(total ?? ""), \(caption)")
    }
}

/// Startup disk: icon and name from the system, a tick bar.
private struct DiskStrip: View {
    var volume: VolumeInfo
    var reclaimable: Int64

    private func share(_ part: Int64) -> Double {
        volume.total > 0 ? Double(part) / Double(volume.total) : 0
    }

    var body: some View {
        let kept = max(0, volume.used - reclaimable)
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(spacing: Theme.Space.m) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: "/"))
                    .resizable()
                    .frame(width: 36, height: 36)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(volume.name).font(.headline)
                    Text("Startup disk").font(.callout).foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Text("\(volume.free.formattedBytes) free of \(volume.total.formattedBytes)").numeric()
            }
            TickBar(segments: [
                TickSegment(share: share(kept), color: Color.primary.opacity(0.5)),
                TickSegment(share: share(min(reclaimable, volume.used)), color: Theme.accent),
            ])
            .frame(height: 14)
            HStack(spacing: Theme.Space.l) {
                LegendDot(color: Color.primary.opacity(0.5), title: "Used", value: kept.formattedBytes)
                if reclaimable > 0 {
                    LegendDot(color: Theme.accent, title: "Can be freed up", value: reclaimable.formattedBytes)
                }
                LegendDot(color: Color.primary.opacity(0.15), title: "Free", value: volume.free.formattedBytes)
            }
        }
        .card(padding: Theme.Space.l)
    }
}

struct ProjectCompactRow: View {
    @EnvironmentObject private var model: AppModel
    var project: DevProject

    var body: some View {
        PanelRow {
            HStack(spacing: Theme.Space.m) {
                Image(systemName: project.ecosystems.first?.symbol ?? "folder")
                    .font(Theme.Typo.body.weight(.semibold))
                    .foregroundStyle(Theme.ecosystemColor(project.ecosystems.first ?? .other))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Theme.ecosystemColor(project.ecosystems.first ?? .other).opacity(0.14)))

                VStack(alignment: .leading, spacing: 2) {
                    Text(project.name)
                        .font(Theme.Typo.row)
                        .foregroundStyle(Theme.textPrimary)
                    Text(project.displayPath)
                        .font(Theme.Typo.caption.weight(.regular))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer()

                Pill(text: project.activity.title,
                     color: Theme.activityColor(project.activity),
                     symbol: project.activity.symbol)

                Text(project.junkSize.formattedBytes)
                    .font(Theme.Typo.metric(13))
                    .foregroundStyle(Theme.textPrimary)
                    .numeric()
                    .frame(width: 78, alignment: .trailing)

                Button("Select") {
                    model.setSelection(project.junk.map(\.id), on: true)
                    withAnimation(Theme.Motion.snappy) { model.section = .projects }
                }
                .buttonStyle(SoftButtonStyle(tint: Theme.accent))
            }
        }
    }
}

/// Start screen before the first scan: a large 3D mark on the left,
/// a title and three bullets of what will be done — on the right.
struct WelcomeHero: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 48) {
            BrandMark(size: 200)
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                Text("Smart cleanup")
                    .font(.system(size: 38, weight: .regular))
                    .foregroundStyle(.white)
                Text("A quick pass over your work folders: finds what\na developer can safely delete.")
                    .font(.system(size: 15))
                    .foregroundStyle(Color.white.opacity(0.72))
                VStack(alignment: .leading, spacing: Theme.Space.m) {
                    feature("cube.box.fill", "Dependencies and builds", Color.hex(0x7F8AFA))
                    feature("shippingbox.fill", "Tool caches", Color.hex(0x5BC8F5))
                    feature("arrow.triangle.branch", "Git check", Color.hex(0x7BE0A0))
                }
                .padding(.top, Theme.Space.s)
                // Launch is a regular button next to the description, not an orb over the screen.
                Button {
                    model.scan()
                } label: {
                    Label("Scan", systemImage: "magnifyingglass")
                        .padding(.horizontal, Theme.Space.s)
                        .padding(.vertical, 3)
                }
                .buttonStyle(PrimaryButtonStyle())
                .keyboardShortcut(.defaultAction)
                .padding(.top, Theme.Space.m)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func feature(_ symbol: String, _ title: String, _ color: Color) -> some View {
        HStack(spacing: Theme.Space.m) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.accentSoft)
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.white.opacity(0.06)))
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white)
        }
    }
}

/// Showcase of every 3D icon shape (`DevClean --orbs`).
struct OrbGallery: View {
    var body: some View {
        HStack(spacing: 40) {
            Orb3D(symbol: "cube.box.fill", color: .hex(0x2F7BFF), shape: .disc, size: 150)
            Orb3D(symbol: "hand.raised.fill", color: .hex(0x22C3EE), shape: .octagon, size: 150)
            Orb3D(symbol: "bolt.fill", color: .hex(0x8E9AAF), shape: .chevron, size: 150)
            Orb3D(symbol: "xmark", color: .hex(0x2F7BFF), shape: .hexagon, size: 150)
            Orb3D(symbol: "cloud.fill", color: .hex(0x22C3EE), shape: .blob, size: 150)
        }
        .frame(maxWidth: .infinity, minHeight: 360)
    }
}
