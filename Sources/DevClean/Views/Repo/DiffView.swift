import SwiftUI

/// Diff of the selected working-copy file — with per-hunk actions.
///
/// Hunks are the main reason the client is needed at all: one change
/// in a file may belong to the current task and another to the next one,
/// and only here can they be separated.
struct DiffView: View {
    @ObservedObject var repo: RepoModel
    @State private var confirmDiscard: GitHunk? = nil

    var body: some View {
        VStack(spacing: 0) {
            if let file = repo.selected {
                header(file)
                Divider().overlay(Theme.separator)
                DiffContentView(diff: repo.diff,
                                isLoading: repo.isLoadingDiff,
                                emptyNote: file.kind == .deleted
                                    ? "The whole file was deleted."
                                    : "The contents did not change — only the permissions or the file type did.") { hunk in
                    hunkActions(hunk, file: file)
                }
            } else {
                EmptyStateView(symbol: "doc.text.magnifyingglass",
                               title: "Select a file",
                               message: "Changed files are on the left. Click any of them to see exactly what changed in it.")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(GlassPanel(radius: Theme.Radius.m))
        .confirmationDialog("Discard this hunk?",
                            isPresented: Binding(get: { confirmDiscard != nil },
                                                 set: { if !$0 { confirmDiscard = nil } })) {
            Button("Discard", role: .destructive) {
                if let hunk = confirmDiscard { repo.discardHunk(hunk) }
                confirmDiscard = nil
            }
            Button("Cancel", role: .cancel) { confirmDiscard = nil }
        } message: {
            Text("The changes in this hunk will be removed from the file. Unlike a stash, there is no way to get them back.")
        }
    }

    // MARK: Header

    private func header(_ file: GitFileChange) -> some View {
        HStack(spacing: Theme.Space.s) {
            ChangeLetter(kind: file.kind)
            VStack(alignment: .leading, spacing: 1) {
                Text(file.name)
                    .font(Theme.Typo.row)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1).truncationMode(.middle)
                Text(file.stage == .index ? "staged · \(file.displayPath)" : file.displayPath)
                    .font(Theme.Typo.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1).truncationMode(.head)
            }
            Spacer(minLength: Theme.Space.s)

            if let diff = repo.diff, !diff.isBinary {
                Text("+\(diff.additions)")
                    .font(Theme.Typo.mono).foregroundStyle(Theme.good)
                Text("−\(diff.deletions)")
                    .font(Theme.Typo.mono).foregroundStyle(Theme.danger)
            }

            if file.stage == .worktree, repo.diff?.isDirtySubmodule == true, let parent = repo.url {
                // A nested repository with changes: nothing to stage until they are committed inside it.
                Button("Open “\(file.name)”") {
                    repo.open(url: parent.appendingPathComponent(file.path), name: file.name)
                }
                .buttonStyle(SoftButtonStyle(tint: Theme.accent))
                .disabled(repo.busy != nil)
                .help("This is a nested repository. Its changes are committed inside it — open it and commit there.")
            } else if file.stage == .worktree {
                Button("Stage file") { repo.stage([file]) }
                    .buttonStyle(SoftButtonStyle(tint: Theme.accent))
                    .disabled(repo.busy != nil)
            } else {
                Button("Unstage file") { repo.unstage([file]) }
                    .buttonStyle(SoftButtonStyle())
                    .disabled(repo.busy != nil)
            }
        }
        .padding(.horizontal, Theme.Space.m)
        .padding(.vertical, Theme.Space.s)
    }

    // MARK: Hunk actions

    @ViewBuilder
    private func hunkActions(_ hunk: GitHunk, file: GitFileChange) -> some View {
        if repo.busyHunk == hunk.index {
            ProgressView().controlSize(.small)
        } else if file.stage == .worktree {
            HunkButton(title: "Stage hunk", symbol: "plus") { repo.stageHunk(hunk) }
                .disabled(repo.busy != nil)
            HunkButton(title: "Discard", symbol: "arrow.uturn.backward", tint: Theme.danger) {
                confirmDiscard = hunk
            }
            .disabled(repo.busy != nil)
        } else {
            HunkButton(title: "Unstage hunk", symbol: "minus") { repo.unstageHunk(hunk) }
                .disabled(repo.busy != nil)
        }
    }
}
