import SwiftUI
import AppKit

struct FindingsView: View {
    @EnvironmentObject private var model: AppModel

    @State private var pendingFolders: [DevProject] = []
    @State private var confirmFolderDelete = false
    @State private var archiveTarget: DevProject? = nil

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(
                title: "Findings",
                subtitle: model.hasScannedOnce
                    ? "\(plural(model.findingsCount, "finding", "findings")) · nothing is deleted without your confirmation"
                    : "Scan your folders first"
            )
            .padding(.horizontal, Theme.Space.xl).padding(.top, Theme.Space.xl).padding(.bottom, Theme.Space.l)

            if !model.hasScannedOnce {
                EmptyStateView(symbol: "lightbulb",
                               title: "Nothing to show yet",
                               message: "After a scan, unpacked GitHub archives, copies of the same project in different folders and abandoned heavyweights show up here.",
                               actionTitle: "Scan",
                               action: { model.scan() })
            } else if model.findingsCount == 0 {
                EmptyStateView(symbol: "checkmark.seal.fill",
                               title: "All clean",
                               message: "No unpacked archives, duplicates or abandoned heavy projects were found.")
            } else {
                AdaptiveScrollView {
                    VStack(alignment: .leading, spacing: Theme.Space.l) {
                        if model.findingsPotential > 0 { summaryCard.appear() }
                        if !model.downloadedArchives.isEmpty { archivesCard.appear(index: 1) }
                        if !model.duplicateGroups.isEmpty { duplicatesCard.appear(index: 2) }
                        if !model.abandonedHeavy.isEmpty { abandonedCard.appear(index: 3) }
                    }
                    .padding(.horizontal, Theme.Space.xl)
                    .padding(.bottom, Theme.Space.xl)
                    // A resolved finding leaves the list with motion.
                    .animation(Theme.Motion.gentle, value: model.findingsCount)
                }
            }
        }
        .confirmationDialog("Delete the whole folder?", isPresented: $confirmFolderDelete) {
            Button("Move to Trash", role: .destructive) {
                model.deleteProjectFolders(pendingFolders)
                pendingFolders = []
            }
            Button("Cancel", role: .cancel) { pendingFolders = [] }
        } message: {
            Text(folderDeleteMessage)
        }
        .sheet(item: $archiveTarget) { project in
            ArchiveSheet(project: project)
        }
    }

    private var folderDeleteMessage: String {
        let size = pendingFolders.reduce(0) { $0 + $1.totalSize }
        let names = pendingFolders.map(\.displayPath).prefix(5).joined(separator: "\n")
        // Without git or with uncommitted edits this may be the only copy of the code.
        let unsafe = pendingFolders.filter { !$0.git.isRepo || $0.git.dirtyFiles > 0 }.count
        let warning = unsafe == 0 ? "" : pendingFolders.count == 1
            ? "\n\nWarning: the code in this folder is not saved in git."
            : "\n\nWarning: the code is not saved in git in \(unsafe) of these \(pendingFolders.count) folders."
        return "This deletes not just junk but the whole folder with everything in it:\n\n\(names)\(warning)\n\n\(size.formattedBytes) in total. Everything moves to the Trash — you can get it back until the Trash is emptied."
    }

    private var archivesSize: Int64 { model.downloadedArchives.reduce(0) { $0 + $1.totalSize } }
    private var copiesSize: Int64 { model.findingsPotential - archivesSize }

    private static let copiesColor = Color.hex(0x8DB8FF)

    // MARK: Summary

    /// How much comes back and what it is made of — like "What can be
    /// freed up" on "Overview".
    private var summaryCard: some View {
        let total = Double(max(model.findingsPotential, 1))
        return VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                Text(model.findingsPotential.formattedBytes)
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(.white)
                    .numeric()
                    .contentTransition(.numericText())
                Text("comes back if you clear out the archives and copies")
                    .font(.callout)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            TickBar(segments: [
                TickSegment(share: Double(archivesSize) / total, color: Theme.accent),
                TickSegment(share: Double(copiesSize) / total, color: Self.copiesColor),
            ])
            .frame(height: 14)
            HStack(spacing: Theme.Space.l) {
                if archivesSize > 0 {
                    LegendDot(color: Theme.accent, title: "Archives", value: archivesSize.formattedBytes)
                }
                if copiesSize > 0 {
                    LegendDot(color: Self.copiesColor, title: "Old copies", value: copiesSize.formattedBytes)
                }
            }
        }
        .card()
    }

    // MARK: Downloaded archives

    private var archivesCard: some View {
        let items = model.downloadedArchives
        let top = items.map(\.totalSize).max() ?? 0
        return VStack(alignment: .leading, spacing: Theme.Space.m) {
            findingHeader(
                icon: "DownloadsFolder", symbol: "arrow.down.doc.fill",
                title: "Unpacked archives from GitHub",
                caption: plural(items.count, "folder", "folders"),
                size: archivesSize,
                explanation: "A downloaded zip, not a clone: most likely there is no history and none of your edits inside. If you need the code, you can download it again."
            )
            rows(items) { project in
                projectRow(project, title: project.name, detail: project.displayPath,
                           top: top, color: Theme.accent) {
                    Pill(text: project.activity.title, color: Theme.textSecondary, quiet: true)
                }
            }
            Button("Delete all archives · \(archivesSize.formattedBytes)") {
                pendingFolders = items
                confirmFolderDelete = true
            }
            .buttonStyle(SoftButtonStyle(tint: Theme.danger))
        }
        .card()
    }

    // MARK: Duplicates

    private var duplicatesCard: some View {
        let groups = model.duplicateGroups
        return VStack(alignment: .leading, spacing: Theme.Space.m) {
            findingHeader(
                icon: "MultipleItemsIcon", symbol: "doc.on.doc.fill",
                title: "Copies of the same project",
                caption: plural(groups.count, "project", "projects"),
                size: copiesSize,
                explanation: "The repository address or the folder name matched. We leave the newest copy alone. The rest may include your deliberate backups — check before deleting."
            )
            ForEach(groups, id: \.key) { group in
                let top = group.projects.map(\.totalSize).max() ?? 0
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: Theme.Space.s) {
                        Text(groupTitle(group.key))
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1).truncationMode(.middle)
                        Text(plural(group.projects.count, "copy", "copies"))
                            .font(.callout)
                            .foregroundStyle(Theme.textTertiary)
                    }
                    .padding(.top, Theme.Space.s)
                    rows(group.projects) { project in
                        let newest = project.id == group.projects.first?.id
                        projectRow(project, title: copyTitle(project, in: group.projects),
                                   detail: changed(project) + " · " + project.displayPath,
                                   top: top, color: newest ? Color.primary.opacity(0.5) : Self.copiesColor,
                                   allowDelete: !newest) {
                            if project.git.dirtyFiles > 0 {
                                Pill(text: "has edits", color: Theme.warn, symbol: "pencil")
                            } else if !project.git.isRepo {
                                Pill(text: "no git", color: Theme.textSecondary, quiet: true)
                            }
                            if newest { Pill(text: "newest", color: Theme.accentSoft) }
                        }
                    }
                }
            }
        }
        .card()
    }

    private func groupTitle(_ key: String) -> String {
        if key.hasPrefix("remote:") { return String(key.dropFirst(7)) }
        return "Folder “\(key.dropFirst(5))”"
    }

    /// The shortest path tail that keeps the copy from being confused with the others.
    private func copyTitle(_ project: DevProject, in group: [DevProject]) -> String {
        let parts = project.url.pathComponents
        let others = group.filter { $0.id != project.id }.map { $0.url.pathComponents }
        for count in 1...max(1, parts.count) {
            let tail = parts.suffix(count)
            if !others.contains(where: { $0.suffix(count).elementsEqual(tail) }) {
                return tail.joined(separator: "/")
            }
        }
        return project.url.lastPathComponent
    }

    private func changed(_ project: DevProject) -> String {
        project.lastActivity > .distantPast ? "modified \(project.lastActivity.relativeText)" : "date unknown"
    }

    // MARK: Abandoned heavyweights

    private var abandonedCard: some View {
        let items = model.abandonedHeavy
        let top = items.map(\.totalSize).max() ?? 0
        return VStack(alignment: .leading, spacing: Theme.Space.m) {
            findingHeader(
                icon: "Clock", symbol: "archivebox.fill",
                title: "Abandoned heavyweights",
                caption: plural(items.count, "project", "projects"),
                size: items.reduce(0) { $0 + $1.totalSize },
                explanation: "No changes for over a year and more than 200 MB on disk. You can pack the source into a zip without dependencies: the archive is usually dozens of times smaller."
            )
            rows(items) { project in
                projectRow(project, title: project.name,
                           detail: "\(project.sourceSize.formattedBytes) of source · \(project.displayPath)",
                           top: top, color: Theme.accent) {
                    if !project.git.hasRemote {
                        Pill(text: "no remote", color: Theme.textSecondary, quiet: true)
                    }
                    Button("Archive") { archiveTarget = project }
                        .buttonStyle(SoftButtonStyle())
                        .fixedSize()
                }
            }
        }
        .card()
    }

    // MARK: Shared

    private func findingHeader(icon: String, symbol: String, title: String,
                               caption: String, size: Int64, explanation: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(spacing: Theme.Space.m) {
                SystemIcon(name: icon, fallback: symbol)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.headline)
                    Text(caption).font(.callout).foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Text(size.formattedBytes)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .numeric()
            }
            Text(explanation)
                .font(.callout)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Rows with thin separators.
    private func rows<Row: View>(_ items: [DevProject],
                                 @ViewBuilder row: @escaping (DevProject) -> Row) -> some View {
        VStack(spacing: 0) {
            ForEach(items) { project in
                row(project)
                    .padding(.vertical, Theme.Space.s)
                    .overlay(alignment: .bottom) {
                        if project.id != items.last?.id {
                            Rectangle().fill(Theme.stroke).frame(height: 1).padding(.leading, 38)
                        }
                    }
            }
        }
    }

    private func projectRow<Marks: View>(_ project: DevProject, title: String, detail: String,
                                         top: Int64, color: Color, allowDelete: Bool = true,
                                         @ViewBuilder marks: () -> Marks) -> some View {
        HStack(spacing: Theme.Space.m) {
            SystemIcon(name: "GenericFolderIcon", fallback: "folder.fill", size: 26)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(Theme.Typo.body.weight(.medium))
                    .foregroundStyle(Theme.textPrimary)
                Text(detail)
                    .font(Theme.Typo.caption.weight(.regular))
                    .foregroundStyle(Theme.textTertiary)
            }
            .lineLimit(1)
            .truncationMode(.middle)
            .help(project.displayPath)
            Spacer(minLength: Theme.Space.s)
            HStack(spacing: 6) { marks() }
                .layoutPriority(1)
            TickBar(segments: [TickSegment(share: top > 0 ? Double(project.totalSize) / Double(top) : 0,
                                           color: color)])
                .frame(width: 98, height: 10)
            Text(project.totalSize.formattedBytes)
                .font(Theme.Typo.metric(12.5))
                .foregroundStyle(Theme.textPrimary)
                .numeric()
                .frame(width: 70, alignment: .trailing)
            folderActions(project, allowDelete: allowDelete)
        }
    }

    @ViewBuilder
    private func folderActions(_ project: DevProject, allowDelete: Bool = true) -> some View {
        HStack(spacing: 6) {
            RowIconButton(symbol: "folder", tint: Theme.textTertiary,
                          help: "Show in Finder") {
                Cleaner.revealInFinder(project.url)
            }

            RowIconButton(symbol: "trash",
                          tint: allowDelete ? Theme.textSecondary : Theme.textTertiary,
                          help: allowDelete ? "Delete the whole folder" : "The newest copy can't be deleted from here",
                          enabled: allowDelete) {
                pendingFolders = [project]
                confirmFolderDelete = true
            }
        }
    }
}

// MARK: - Archiving

struct ArchiveSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var project: DevProject
    @State private var excludeJunk = true
    @State private var destination: URL

    init(project: DevProject) {
        self.project = project
        _destination = State(initialValue: ArchiveService.suggestedArchiveURL(for: project))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Archive “\(project.name)”")
                .font(Theme.Typo.section)
                .foregroundStyle(Theme.textPrimary)

            Text("The folder is packed into a zip and the original moves to the Trash. To restore it, unpack the archive.")
                .font(Theme.Typo.secondary)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 7) {
                row("On disk now", project.totalSize.formattedBytes)
                row("Source", project.sourceSize.formattedBytes)
                row("Dependencies and builds", project.junkSize.formattedBytes)
            }
            .card(padding: Theme.Space.m)

            Toggle(isOn: $excludeJunk) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Leave dependencies out of the archive")
                        .font(Theme.Typo.body)
                        .foregroundStyle(Theme.textPrimary)
                    Text("The archive will be about \(project.sourceSize.formattedBytes) before compression instead of \(project.totalSize.formattedBytes)")
                        .font(Theme.Typo.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .toggleStyle(.switch)

            HStack(spacing: 8) {
                Text(destination.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .font(Theme.Typo.mono)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1).truncationMode(.middle)
                Spacer()
                Button("Choose location…") { pickDestination() }
                    .buttonStyle(SoftButtonStyle())
            }

            if !project.git.hasRemote && project.git.isRepo {
                HStack(spacing: 7) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.warn)
                    Text("The project has no remote repository — after archiving, the only copy will be in the zip.")
                        .font(Theme.Typo.secondary)
                        .foregroundStyle(Theme.warn)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(9)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.xs, style: .continuous).fill(Theme.warn.opacity(0.1)))
            }

            HStack {
                Button("Cancel") { dismiss() }
                    .buttonStyle(SoftButtonStyle())
                Spacer()
                Button("Archive and remove folder") {
                    model.archiveAndRemove(project, to: destination, excludingJunk: excludeJunk)
                    dismiss()
                }
                .buttonStyle(PrimaryButtonStyle())
            }
        }
        .padding(Theme.Space.xl)
        .frame(width: 460)
        .background(Theme.sheet)
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(Theme.Typo.secondary).foregroundStyle(Theme.textSecondary)
            Spacer()
            Text(value).font(Theme.Typo.metric(11.5))
                .foregroundStyle(Theme.textPrimary)
        }
    }

    private func pickDestination() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = destination.lastPathComponent
        panel.directoryURL = destination.deletingLastPathComponent()
        panel.allowedContentTypes = [.zip]
        panel.prompt = "Save"
        if panel.runModal() == .OK, let url = panel.url { destination = url }
    }
}
