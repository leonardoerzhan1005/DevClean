import SwiftUI

/// Two file lists: what is already staged and what is not yet.
///
/// Two lists rather than one with checkboxes is a deliberate choice:
/// a partially staged file shows up in both at once, and that is the only
/// way to show such a state honestly.
struct ChangesPanel: View {
    @ObservedObject var repo: RepoModel
    @State private var confirmStash: [GitFileChange]? = nil

    var body: some View {
        VStack(spacing: Theme.Space.m) {
            list(title: "Staged",
                 subtitle: "goes into the commit",
                 files: repo.copy.staged,
                 accent: Theme.good,
                 action: .unstage)

            if !repo.copy.conflicted.isEmpty {
                list(title: "Conflicts",
                     subtitle: "resolve in your editor",
                     files: repo.copy.conflicted,
                     accent: Theme.danger,
                     action: nil)
            }

            list(title: "Changes",
                 subtitle: "not in the commit yet",
                 files: repo.copy.unstaged,
                 accent: Theme.accent,
                 action: .stage)
        }
        .confirmationDialog("Remove changes from the working copy?",
                            isPresented: Binding(get: { confirmStash != nil },
                                                 set: { if !$0 { confirmStash = nil } })) {
            Button("Move to stash") {
                if let files = confirmStash { repo.stashAway(files) }
                confirmStash = nil
            }
            Button("Cancel", role: .cancel) { confirmStash = nil }
        } message: {
            Text("The changes go to the stash and the files return to the state of the last commit. "
                 + "To bring everything back: git stash pop.")
        }
    }

    private enum RowAction { case stage, unstage }

    /// How many rows we show in one list.
    private let rowLimit = 200

    @ViewBuilder
    private func list(title: String, subtitle: String, files: [GitFileChange],
                      accent: Color, action: RowAction?) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(spacing: Theme.Space.xs + 2) {
                Text(title)
                    .font(Theme.Typo.row)
                    .foregroundStyle(Theme.textPrimary)
                Text("\(files.count)")
                    .font(Theme.Typo.caption)
                    .foregroundStyle(accent)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(accent.opacity(0.15)))
                Spacer()
                if !files.isEmpty, let action {
                    Button(action == .stage ? "Stage all" : "Unstage all") {
                        action == .stage ? repo.stageAll() : repo.unstageAll()
                    }
                    .buttonStyle(.plain)
                    .font(Theme.Typo.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .disabled(repo.busy != nil)
                }
            }
            .padding(.horizontal, Theme.Space.xs)

            if files.isEmpty {
                Text(subtitle)
                    .font(Theme.Typo.secondary)
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.horizontal, Theme.Space.xs)
                    .padding(.vertical, Theme.Space.xs)
            } else {
                // A lazy stack and a cap on the row count: after `git clean`
                // or a first run the list can hold thousands of files, and
                // drawing them all means hanging the window for a list
                // nobody will scroll through anyway.
                LazyVStack(spacing: 0) {
                    ForEach(files.prefix(rowLimit), id: \.id) { file in
                        row(file, action: action, accent: accent)
                    }
                    if files.count > rowLimit {
                        Text("…and \(files.count - rowLimit) more. “\(action == .stage ? "Stage all" : "Unstage all")” applies to all of them.")
                            .font(Theme.Typo.caption)
                            .foregroundStyle(Theme.textTertiary)
                            .padding(.horizontal, Theme.Space.s)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .background(GlassPanel(radius: Theme.Radius.s))
            }
        }
    }

    private func row(_ file: GitFileChange, action: RowAction?, accent: Color) -> some View {
        let isSelected = repo.selected?.id == file.id

        return HStack(spacing: Theme.Space.s) {
            if let action {
                Button {
                    action == .stage ? repo.stage([file]) : repo.unstage([file])
                } label: {
                    Image(systemName: action == .stage ? "plus.circle" : "minus.circle")
                        .font(.system(size: 13))
                        .foregroundStyle(accent)
                }
                .buttonStyle(.plain)
                .disabled(repo.busy != nil)
                .help(action == .stage ? "Stage file" : "Unstage file")
            }

            ChangeLetter(kind: file.kind)

            VStack(alignment: .leading, spacing: 0) {
                Text(file.name)
                    .font(Theme.Typo.body)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1).truncationMode(.middle)
                if !file.directory.isEmpty {
                    Text(file.directory)
                        .font(Theme.Typo.caption)
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1).truncationMode(.head)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Space.s)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.xs, style: .continuous)
                .fill(isSelected ? Theme.accent.opacity(0.16) : .clear)
                .padding(.horizontal, 3)
        )
        .onTapGesture { repo.select(file) }
        .help(file.displayPath)
        .contextMenu {
            if file.stage == .worktree {
                Button("Stage") { repo.stage([file]) }
                Button("Move changes to stash") { confirmStash = [file] }
            } else {
                Button("Unstage") { repo.unstage([file]) }
            }
            Divider()
            Button("Show in Finder") { reveal(file) }
        }
    }

    private func reveal(_ file: GitFileChange) {
        guard let root = repo.url else { return }
        Cleaner.revealInFinder(root.appendingPathComponent(file.path))
    }
}
