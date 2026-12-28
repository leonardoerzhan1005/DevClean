import SwiftUI

struct SystemJunkView: View {
    @EnvironmentObject private var model: AppModel
    @State private var trashToEmpty: TrashInfo? = nil
    @State private var confirmEmpty = false
    @State private var expanded: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(
                title: "System Junk",
                subtitle: model.systemJunk.groups.isEmpty
                    ? "App caches, logs, old installers and Trash"
                    : "\(model.systemJunk.total.formattedBytes) can be removed",
                trailing: AnyView(
                    HStack(spacing: 8) {
                        Button("Select safe") {
                            let ids = model.systemJunk.groups
                                .filter { $0.id != "device-backups" }
                                .flatMap(\.items)
                                .filter { $0.risk != .careful }
                                .map(\.id)
                            model.setSelection(ids, on: true)
                        }
                        .buttonStyle(SoftButtonStyle(tint: Theme.accent))
                        Button("Refresh") { model.scanSystemJunk() }
                            .buttonStyle(SoftButtonStyle())
                    })
            )
            .padding(.horizontal, Theme.Space.xl).padding(.top, Theme.Space.xl).padding(.bottom, Theme.Space.m)

            if model.isScanningSystem {
                LoadingPanel(
                    title: "Checking system junk",
                    detail: model.sideProgress.detail,
                    hint: "App caches, logs, old installers and Trash. Nothing is deleted without your confirmation.",
                    symbol: "trash.fill")
            } else if model.systemJunk.groups.isEmpty && model.systemJunk.trashes.isEmpty {
                EmptyStateView(symbol: "sparkles",
                               title: "All clean",
                               message: "No large app caches, logs or old installers were found.",
                               actionTitle: "Check again",
                               action: { model.scanSystemJunk() })
            } else {
                GeometryReader { geo in
                    let density = RowDensity(contentWidth: geo.size.width)
                    AdaptiveScrollView {
                    VStack(alignment: .leading, spacing: Theme.Space.l) {
                        if !model.systemJunk.trashes.isEmpty { trashCard.appear() }
                        ForEach(Array(model.systemJunk.groups.enumerated()), id: \.element.id) { index, group in
                            CacheGroupView(group: group, expanded: $expanded, density: density,
                                           top: model.systemJunk.groups.flatMap(\.items).map(\.size).max() ?? 0)
                                .appear(index: min(index + 1, 9))
                        }
                        skippedNote.appear(index: 10)
                    }
                    .padding(.horizontal, Theme.Space.xl)
                    .padding(.bottom, model.selectedCount > 0 ? 80 : Theme.Space.xl)
                    }
                }
            }
        }
        .onAppear { model.scanSystemJunkIfNeeded() }
        .confirmationDialog("Empty Trash?", isPresented: $confirmEmpty) {
            Button("Empty permanently", role: .destructive) {
                if let trash = trashToEmpty { model.emptyTrash(trash) }
                trashToEmpty = nil
            }
            Button("Cancel", role: .cancel) { trashToEmpty = nil }
        } message: {
            if let trash = trashToEmpty {
                Text("\(plural(trash.itemCount, "item", "items")), \(trash.size.formattedBytes) in total, will be permanently deleted. This is the only action in DevClean that cannot be undone.")
            }
        }
    }

    private var trashCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 9) {
                Image(systemName: "trash.fill")
                    .font(Theme.Typo.body.weight(.semibold))
                    .foregroundStyle(Theme.danger)
                Text("Trash")
                    .font(Theme.Typo.row)
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Text(model.systemJunk.trashSize.formattedBytes)
                    .font(Theme.Typo.metric(12.5))
                    .foregroundStyle(Theme.textSecondary)
            }
            Text("Disk space is not freed until the Trash is emptied — that includes cleanups done in DevClean.")
                .font(Theme.Typo.secondary)
                .foregroundStyle(Theme.textSecondary)

            ForEach(model.systemJunk.trashes) { trash in
                HStack(spacing: 10) {
                    Image(systemName: "externaldrive.fill")
                        .font(.system(size: 14)).foregroundStyle(Theme.textTertiary)
                        .frame(width: 20)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(trash.volume)
                            .font(Theme.Typo.body.weight(.medium))
                            .foregroundStyle(Theme.textPrimary)
                        Text(plural(trash.itemCount, "item", "items"))
                            .font(Theme.Typo.caption).foregroundStyle(Theme.textTertiary)
                    }
                    Spacer()
                    Button("Show") { Cleaner.revealInFinder(trash.url) }
                        .buttonStyle(SoftButtonStyle())
                    Text(trash.size.formattedBytes)
                        .font(Theme.Typo.metric(12))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(width: 76, alignment: .trailing)
                    Button("Empty") {
                        trashToEmpty = trash
                        confirmEmpty = true
                    }
                    .buttonStyle(SoftButtonStyle(tint: Theme.danger))
                }
                .padding(.vertical, 4).padding(.horizontal, 8)
            }
        }
        .card()
    }

    private var skippedNote: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("What DevClean deliberately does not do")
                .font(Theme.Typo.body.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
            ForEach([
                "Does not remove language files from apps: on modern macOS that breaks the bundle signature and the app stops launching.",
                "Does not “free up RAM”: macOS manages memory itself, and forced purging only slows things down.",
                "Does not repair permissions: Apple removed that operation back in El Capitan, it does nothing.",
                "Does not scan for viruses: an honest antivirus needs a signature database and constant updates — faking that would be dishonest."
            ], id: \.self) { line in
                HStack(alignment: .top, spacing: 7) {
                    Image(systemName: "minus.circle")
                        .font(Theme.Typo.caption)
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.top, 2)
                    Text(line)
                        .font(Theme.Typo.caption)
                        .foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .card(padding: Theme.Space.m)
    }
}
