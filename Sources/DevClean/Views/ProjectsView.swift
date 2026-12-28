import SwiftUI

struct ProjectsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var expanded: Set<String> = []
    @State private var publishTarget: DevProject? = nil
    @State private var commitTarget: DevProject? = nil
    @Environment(\.isSnapshotRendering) private var isSnapshot

    var body: some View {
        VStack(spacing: 0) {
            toolbar
                .padding(.horizontal, Theme.Space.xl)
                .padding(.top, Theme.Space.xl)
                .padding(.bottom, Theme.Space.l)

            if model.isScanning && model.projects.isEmpty {
                LoadingPanel(title: "Scanning dev folders",
                             detail: model.progress.detail,
                             hint: "Measuring the size of each project and, separately, the dependencies and builds inside it.",
                             symbol: "folder.fill.badge.gearshape")
            } else if model.projects.isEmpty {
                EmptyStateView(
                    symbol: "folder.badge.questionmark",
                    title: model.hasScannedOnce ? "No projects found" : "Not scanned yet",
                    message: model.hasScannedOnce
                        ? "Check the list of dev folders in Settings — your code may live somewhere else or deeper than the current scan depth."
                        : "Click “Scan” on the left and DevClean will go through your dev folders.",
                    actionTitle: model.hasScannedOnce ? "Open Settings" : "Scan",
                    action: { model.hasScannedOnce ? (model.section = .settings) : model.scan() }
                )
            } else {
                // Measure the width once for the whole list. If each row
                // decides for itself (ViewThatFits), neighboring rows end up with
                // a different set of columns — the table looks ragged.
                GeometryReader { geo in
                    let density = RowDensity(contentWidth: geo.size.width)
                    let visible = model.filteredProjects
                    let top = visible.map(\.junkSize).max() ?? 0
                    AdaptiveScrollView {
                    VStack(spacing: Theme.Space.l) {
                    summaryCard
                    LazyVStack(spacing: 0) {
                        // There is data, but the filter or search left no rows.
                        if visible.isEmpty {
                            NoMatchesView(
                                message: "Projects were found, but none of them match the current search and activity filter.") {
                                withAnimation(Theme.Motion.gentle) {
                                    model.projectSearch = ""
                                    model.activityFilter = nil
                                    model.showOnlyWithJunk = false
                                }
                            }
                            .frame(minHeight: 300)
                        }
                        // The index is capped: the cascade matters on the first screen,
                        // after that rows appear as you scroll and have no reason
                        // to wait half a second for their turn.
                        ForEach(Array(visible.enumerated()), id: \.element.id) { index, project in
                            ProjectRow(
                                project: project,
                                density: density,
                                top: top,
                                isExpanded: expanded.contains(project.id)
                                    || (isSnapshot && index == 0 && CommandLine.arguments.contains("--expand")),
                                toggleExpand: {
                                    withAnimation(Theme.Motion.gentle) {
                                        if expanded.contains(project.id) { expanded.remove(project.id) }
                                        else { expanded.insert(project.id) }
                                    }
                                },
                                onCommit: { commitTarget = project },
                                onPublish: { publishTarget = project }
                            )
                            .overlay(alignment: .bottom) {
                                if index < visible.count - 1 {
                                    Rectangle().fill(Theme.stroke).frame(height: 1).padding(.leading, 86)
                                }
                            }
                            .appear(index: min(index, 9))
                        }
                    }
                    .background(GlassPanel(radius: Theme.Radius.m))
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.m, style: .continuous))
                    }
                    .padding(.horizontal, Theme.Space.xl)
                    .padding(.bottom, model.selectedCount > 0 ? 80 : Theme.Space.xl)
                    // Changing the filter or sort order rebuilds the list
                    // with motion, not by swapping the frame.
                    .animation(Theme.Motion.gentle, value: visible.map(\.id))
                    }
                }
            }
        }
        .gitSheets(publish: $publishTarget, commit: $commitTarget, log: $model.gitLog)
        // Accounts are queried over the network: once, not on every visit to the screen.
        .onAppear { if model.gitAccounts.isEmpty { model.refreshGitEnvironment() } }
    }

    /// Which layers make up the size of the projects, and what rebuildable data sits
    /// in places nobody has returned to for a long time.
    private var summaryCard: some View {
        let whole = model.projects.reduce(Int64(0)) { $0 + $1.totalSize }
        let junk = model.projectJunkTotal
        let layers = ProjectLayer.allCases.map { layer in
            (layer: layer, size: model.projects.reduce(Int64(0)) { $0 + $1.size(of: layer) })
        }.filter { $0.size > 0 }
        return VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(spacing: Theme.Space.m) {
                SystemIcon(name: SystemIcon.name(for: .projects), fallback: "folder.fill")
                    .accessibilityHidden(true)
                Text(junk.formattedBytes)
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(.white)
                    .numeric()
                    .contentTransition(.numericText())
                Text("can be restored with a command")
                    .font(.callout)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                Spacer(minLength: Theme.Space.s)
                Button("Select recommended") {
                    withAnimation(Theme.Motion.snappy) { model.selectRecommended() }
                }
                .buttonStyle(SoftButtonStyle())
                .fixedSize()
                .help("Select what DevClean suggests removing. Nothing is deleted on its own.")
            }
            TickBar(segments: layers.map {
                TickSegment(share: Double($0.size) / Double(max(whole, 1)), color: $0.layer.tickColor)
            })
            .frame(height: 14)
            FlowRow {
                ForEach(layers, id: \.layer) { part in
                    LegendDot(color: part.layer.tickColor, title: part.layer.title, value: part.size.formattedBytes)
                        .help(part.layer.recovery)
                }
            }
            idleLayers
        }
        .card()
    }

    /// Builds and dependencies of projects untouched for two months or more:
    /// they can be cleared in one click without affecting what is in use.
    @ViewBuilder
    private var idleLayers: some View {
        let idle = model.projects.filter { $0.activity >= .dormant }
        let parts = [ProjectLayer.dependencies, .build].map { layer in
            (layer: layer, entries: idle.flatMap { $0.junk.filter { $0.layer == layer && $0.size > 0 } })
        }.filter { !$0.entries.isEmpty }
        Rectangle().fill(Theme.stroke).frame(height: 1)
        if parts.isEmpty {
            Text("Projects untouched for more than two months have no builds or dependencies.")
                .font(.callout)
                .foregroundStyle(Theme.textSecondary)
        } else {
            FlowRow(spacing: Theme.Space.s) {
                Text("In projects untouched for more than two months:")
                    .font(.callout)
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.vertical, 6)
                ForEach(parts, id: \.layer) { part in
                    Button("\(part.layer.title) \(part.entries.reduce(Int64(0)) { $0 + $1.size }.formattedBytes)") {
                        withAnimation(Theme.Motion.snappy) {
                            model.setSelection(part.entries.map(\.id), on: true)
                        }
                    }
                    .buttonStyle(SoftButtonStyle())
                    .help("Select this layer in inactive projects. " + part.layer.recovery)
                }
            }
        }
    }

    private var toolbar: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            SectionHeader(
                title: "Projects",
                subtitle: "Showing \(model.filteredProjects.count) of \(model.projects.count)",
                trailing: AnyView(
                    Menu {
                        ForEach(ProjectSort.allCases) { sort in
                            Button {
                                withAnimation(Theme.Motion.gentle) { model.projectSort = sort }
                            } label: {
                                Label(sort.title, systemImage: model.projectSort == sort ? "checkmark" : "")
                            }
                        }
                    } label: {
                        Text(model.projectSort.title + " ▾")
                    }
                    .menuStyle(.button)
                    .menuIndicator(.hidden)
                    .buttonStyle(SoftButtonStyle())
                    .fixedSize()
                    .help("Sort order")
                )
            )

            // Search and the toggle share one row, the filters get their own.
            // In a single row on a narrow window they took space from each other:
            // the search field shrank and the chips ran into the toggle.
            HStack(spacing: Theme.Space.m) {
                HStack(spacing: Theme.Space.s - 2) {
                    Image(systemName: "magnifyingglass")
                        .font(Theme.Typo.secondary)
                        .foregroundStyle(Theme.textTertiary)
                    // ImageRenderer does not draw input fields — text replaces them in the snapshot.
                    if isSnapshot {
                        Text("Search by name or path")
                            .font(Theme.Typo.body)
                            .foregroundStyle(Theme.textTertiary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        TextField("Search by name or path", text: $model.projectSearch)
                            .textFieldStyle(.plain)
                            .font(Theme.Typo.body)
                    }
                }
                .padding(.horizontal, Theme.Space.m).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.08)))
                .frame(maxWidth: 280)

                Spacer(minLength: Theme.Space.s)

                Group {
                    if isSnapshot {
                        Label("Only with junk", systemImage: model.showOnlyWithJunk ? "checkmark.square.fill" : "square")
                    } else {
                        Toggle("Only with junk", isOn: $model.showOnlyWithJunk)
                            .toggleStyle(.checkbox)
                    }
                }
                .font(Theme.Typo.secondary)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .fixedSize()
            }

            AdaptiveScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Theme.Space.s) {
                    filterChip(title: "All", isOn: model.activityFilter == nil) {
                        withAnimation(Theme.Motion.snappy) { model.activityFilter = nil }
                    }
                    ForEach(ActivityLevel.allCases) { level in
                        // Count the same thing the list will show with this checkbox on.
                        let count = model.projects.filter {
                            $0.activity == level && (!model.showOnlyWithJunk || $0.junkSize > 0)
                        }.count
                        if count > 0 {
                            filterChip(title: "\(level.title) · \(count)",
                                       isOn: model.activityFilter == level) {
                                withAnimation(Theme.Motion.snappy) {
                                    model.activityFilter = (model.activityFilter == level) ? nil : level
                                }
                            }
                        }
                    }
                }
                .padding(.vertical, 1)
            }
        }
    }

    private func filterChip(title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(Theme.Typo.secondary.weight(isOn ? .semibold : .regular))
                .foregroundStyle(isOn ? Color.white : Theme.textSecondary)
                // A chip is one line. Otherwise "Stale · 10" breaks
                // in half and the filter row becomes two rows tall.
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, Theme.Space.m - 2).padding(.vertical, Theme.Space.xs + 1)
                .background(Capsule().fill(isOn ? Theme.accent : Color.white.opacity(0.08)))
                .animation(Theme.Motion.snappy, value: isOn)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Project row

struct ProjectRow: View {
    @EnvironmentObject private var model: AppModel
    var project: DevProject
    var density: RowDensity = .full
    /// The most junk in a single project in the list — the length of the full bar.
    /// Comparing by total size doesn't work: one heavy project squeezed all the others.
    var top: Int64 = 0
    var isExpanded: Bool
    var toggleExpand: () -> Void
    var onCommit: () -> Void = {}
    var onPublish: () -> Void = {}

    @State private var hovering = false

    private var allSelected: Bool {
        !project.junk.isEmpty && project.junk.allSatisfy { model.isSelected($0.id) }
    }
    private var someSelected: Bool {
        project.junk.contains { model.isSelected($0.id) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Theme.Space.m) {
                SelectBox(isOn: allSelected, enabled: !project.junk.isEmpty) {
                    model.setSelection(project.junk.map(\.id), on: !allSelected)
                }

                SystemIcon(name: "DeveloperFolderIcon",
                           fallback: project.ecosystems.first?.symbol ?? "folder", size: 32)
                    .accessibilityHidden(true)

                identity

                Spacer(minLength: Theme.Space.s)

                // As the window narrows, columns drop out one by one, starting with the least
                // important. They used to hold their ground and squeezed the project
                // name down to nothing, so it broke letter by letter.
                HStack(spacing: Theme.Space.m) {
                    if density.showsActivity { activityColumn }
                    if density.showsWeight { weightColumn }
                    junkColumn
                }

                Button(action: toggleExpand) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .animation(Theme.Motion.snappy, value: isExpanded)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            if isExpanded {
                Divider().overlay(Theme.stroke).padding(.vertical, Theme.Space.m - 2)
                layers
                    .padding(.bottom, project.junk.isEmpty ? 0 : Theme.Space.s)
                VStack(spacing: 6) {
                    ForEach(project.junk.sorted { $0.size > $1.size }) { entry in
                        JunkRowView(entry: entry, projectPath: project.url)
                    }
                    if !project.issues.isEmpty {
                        gitAdvice
                    }
                }
                HStack(spacing: 8) {
                    Button("Show in Finder") { Cleaner.revealInFinder(project.url) }
                        .buttonStyle(SoftButtonStyle())
                    Button("Open in Terminal") { Cleaner.openInTerminal(project.url) }
                        .buttonStyle(SoftButtonStyle())
                    Spacer()
                    if let branch = project.git.branch {
                        Pill(text: branch, color: Theme.teal, symbol: "arrow.triangle.branch", quiet: true)
                    }
                    if project.git.stashes > 0 {
                        Pill(text: "\(project.git.stashes) stash", color: Theme.warn, symbol: "tray.full")
                    }
                }
                .padding(.top, Theme.Space.m - 2)
                .transition(.opacity.combined(with: .offset(y: -6)))
            }
        }
        .padding(.horizontal, Theme.Space.l)
        .padding(.vertical, Theme.Space.m)
        .background(Theme.accent.opacity(someSelected ? 0.12 : 0))
        .background(Color.white.opacity(hovering ? 0.03 : 0))
        .onHover { hovering = $0 }
        .animation(Theme.Motion.gentle, value: isExpanded)
        .contextMenu {
            Button("Show in Finder") { Cleaner.revealInFinder(project.url) }
            Button("Open in Terminal") { Cleaner.openInTerminal(project.url) }
            Divider()
            Button("Select all junk in this project") { model.setSelection(project.junk.map(\.id), on: true) }
            Button("Clear selection") { model.setSelection(project.junk.map(\.id), on: false) }
        }
    }

    /// What this project's size is made of.
    private var layers: some View {
        let parts = ProjectLayer.allCases.map { (layer: $0, size: project.size(of: $0)) }.filter { $0.size > 0 }
        let whole = Double(max(project.totalSize, 1))
        return VStack(alignment: .leading, spacing: Theme.Space.s) {
            TickBar(segments: parts.map { TickSegment(share: Double($0.size) / whole, color: $0.layer.tickColor) })
                .frame(height: 10)
            FlowRow {
                ForEach(parts, id: \.layer) { part in
                    LegendDot(color: part.layer.tickColor, title: part.layer.title, value: part.size.formattedBytes)
                        .help(part.layer.recovery)
                }
            }
            if project.size(of: .unknown) > 0, !project.topUnknown.isEmpty {
                Text("Unrecognized in: " + project.topUnknown
                    .map { "\($0.name) \($0.size.formattedBytes)" }.joined(separator: " · "))
                    .font(Theme.Typo.caption.weight(.regular))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Name, stack and path. The name never wraps and is the last to give up
    /// space — it is how the project is recognized.
    private var identity: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: Theme.Space.s - 2) {
                Text(project.name)
                    .font(Theme.Typo.row)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    // Hard minimum: even in the narrowest window the name
                    // must keep something the project can be recognized by,
                    // not a blank space or a lone ellipsis.
                    .frame(minWidth: 86, alignment: .leading)
                    .layoutPriority(2)

                // The stack is reference, not status: the only things left in color are
                // a problem (danger) and the activity on the right. Labels shrink
                // and truncate before the name.
                HStack(spacing: Theme.Space.s - 2) {
                    ForEach(project.ecosystems.prefix(density.ecosystemPills)) { eco in
                        Pill(text: eco.title, color: Theme.ecosystemColor(eco), quiet: true, stack: eco)
                    }
                }
                .layoutPriority(-1)
            }
            // Git state goes in a quiet line: cleaning junk doesn't touch the code,
            // and a red badge on every project stops meaning anything.
            HStack(spacing: Theme.Space.xs) {
                server
                Text(project.displayPath)
                    .truncationMode(.middle)
                if let issue = project.issues.first(where: { $0.severity == 2 }) {
                    Text("· " + issue.title.prefix(1).lowercased() + issue.title.dropFirst())
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize()
                } else if project.git.isRepo, !project.git.hasRemote {
                    Text("· only on this Mac")
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize()
                }
            }
            .font(Theme.Typo.caption.weight(.regular))
            .foregroundStyle(Theme.textTertiary)
            .lineLimit(1)
        }
        .frame(minWidth: 150, alignment: .leading)
        .layoutPriority(1)
    }

    /// Which server hosts the project: a GitHub or GitLab mark, or the address in words for an unrecognized one.
    @ViewBuilder
    private var server: some View {
        if let address = project.git.remoteURL.flatMap(GitHosting.parse) {
            let kind = GitHosting.kind(ofHost: address.host, accounts: model.gitAccounts)
            if kind == .other {
                Text(address.host + " ·")
                    .fixedSize()
            } else {
                ServerMark(kind: kind, size: 11)
                    .foregroundStyle(Theme.textSecondary)
                    .help("\(kind == .github ? "GitHub" : "GitLab") · \(address.host)/\(address.owner)/\(address.name)")
            }
        } else if project.git.isRepo {
            // There is a repository but no server: the same crossed-out icon as in "Git Health".
            Image(systemName: "icloud.slash")
                .font(.system(size: 10))
                .help("Only on this Mac: the project isn't published anywhere")
        }
    }

    private var activityColumn: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(project.activity.title)
                .font(Theme.Typo.secondary)
                .foregroundStyle(Theme.textSecondary)
            Text(project.lastActivity > .distantPast ? project.lastActivity.relativeText : "no data")
                .font(Theme.Typo.caption.weight(.regular))
                .foregroundStyle(Theme.textTertiary)
        }
        .lineLimit(1)
        .frame(width: 104, alignment: .trailing)
    }

    private var weightColumn: some View {
        TickBar(segments: [
            TickSegment(share: Double(project.junkSize) / Double(max(top, 1)), color: Theme.accent),
        ])
        .frame(width: 126, height: 10)
    }

    private var junkColumn: some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(project.junkSize.formattedBytes)
                .font(Theme.Typo.metric(14))
                .foregroundStyle(project.junkSize > 0 ? Theme.textPrimary : Theme.textTertiary)
                .lineLimit(1)
                .contentTransition(.numericText())
            Text("of \(project.totalSize.formattedBytes)")
                .font(Theme.Typo.caption.weight(.regular))
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(1)
        }
        .frame(width: 84, alignment: .trailing)
    }

    private var gitAdvice: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs + 1) {
            ForEach(project.issues) { issue in
                HStack(spacing: Theme.Space.s) {
                    Image(systemName: issue.symbol)
                        .font(.system(size: 14))
                        .foregroundStyle(issue.severity == 2 ? Theme.warn : Theme.textTertiary)
                        .frame(width: 16)
                    Text(issue.title + (issue == .uncommitted ? " (\(project.git.dirtyFiles))" : ""))
                        .font(Theme.Typo.secondary)
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                    GitIssueButton(project: project, issue: issue, commit: onCommit, publish: onPublish)
                        .help(issue.advice)
                }
            }
        }
        .padding(.horizontal, Theme.Space.m)
        .padding(.vertical, Theme.Space.s)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.xs, style: .continuous).fill(Color.white.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.xs, style: .continuous).strokeBorder(Theme.stroke, lineWidth: 1))
    }
}

struct JunkRowView: View {
    @EnvironmentObject private var model: AppModel
    var entry: JunkEntry
    var projectPath: URL

    private var relativePath: String {
        let full = entry.path.path
        let base = projectPath.path + "/"
        // The Mac disk is case-insensitive: "Projects" and "projects" are the same folder.
        return full.lowercased().hasPrefix(base.lowercased()) ? String(full.dropFirst(base.count)) : full
    }

    var body: some View {
        HStack(spacing: 10) {
            SelectBox(isOn: model.isSelected(entry.id)) { model.toggle(entry.id) }

            Image(systemName: "shippingbox")
                .font(.system(size: 14))
                .foregroundStyle(Theme.confidenceColor(entry.confidence))
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 1) {
                Text(relativePath)
                    .font(Theme.Typo.mono)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text("Comes back with: \(entry.restoreHint)")
                    .font(Theme.Typo.caption)
                    .foregroundStyle(Theme.textTertiary)
            }

            Spacer()

            Pill(text: entry.confidence.title, color: Theme.confidenceColor(entry.confidence))

            Text(entry.size.formattedBytes)
                .font(Theme.Typo.metric(12))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 72, alignment: .trailing)
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 8)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.xs, style: .continuous)
                .fill(model.isSelected(entry.id) ? Theme.accent.opacity(0.09) : Color.clear)
        )
        .contentShape(Rectangle())
        .onTapGesture { model.toggle(entry.id) }
    }
}
