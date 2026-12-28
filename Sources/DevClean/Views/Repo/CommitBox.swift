import SwiftUI

/// The commit message and everything worth knowing before creating the commit.
struct CommitBox: View {
    @ObservedObject var repo: RepoModel
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            if let operation = repo.copy.operationInProgress {
                banner(symbol: "exclamationmark.triangle.fill", color: Theme.warn,
                       title: operation.title, text: operation.hint)
            } else if !repo.identityConfigured {
                banner(symbol: "person.crop.circle.badge.exclamationmark", color: Theme.danger,
                       title: "Committer name is not set",
                       text: "git config --global user.name \"…\" and user.email — without them git refuses to commit.")
            } else if !repo.copy.conflicted.isEmpty {
                banner(symbol: "arrow.triangle.branch", color: Theme.danger,
                       title: "There are conflicts",
                       text: "Resolve them in your editor and stage the files — you cannot commit until then.")
            } else if !repo.stagedSecrets.isEmpty {
                banner(symbol: "exclamationmark.octagon.fill", color: Theme.danger,
                       title: "Files with secrets will go into the commit",
                       text: repo.stagedSecrets.joined(separator: ", ")
                           + ". Unstage them and add them to .gitignore.")
            }

            ZStack(alignment: .topLeading) {
                TextEditor(text: $repo.message)
                    .font(Theme.Typo.body)
                    .scrollContentBackground(.hidden)
                    .focused($focused)
                    .frame(height: 74)
                    .padding(6)
                if repo.message.isEmpty {
                    Text(repo.amend ? "New message for the last commit"
                         : "What changed? The first line is the title")
                        .font(Theme.Typo.body)
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.horizontal, 11).padding(.vertical, 14)
                        .allowsHitTesting(false)
                }
            }
            .background(RoundedRectangle(cornerRadius: Theme.Radius.xs, style: .continuous)
                .fill(Theme.cardHover.opacity(0.6)))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.xs, style: .continuous)
                .strokeBorder(focused ? Theme.accent.opacity(0.6) : Theme.stroke, lineWidth: 1))

            // Two rows, not one: in a 330pt column the toggles,
            // the caption and the button in one row squeeze the button down to "Co…".
            HStack(spacing: Theme.Space.m) {
                Toggle("Amend last commit", isOn: $repo.amend)
                    .toggleStyle(.checkbox)
                    .font(Theme.Typo.secondary)
                    .disabled(repo.copy.isEmptyRepo || repo.busy != nil)
                    .help("git commit --amend: replace the last commit instead of creating a new one")

                Toggle("and push", isOn: $repo.pushAfterCommit)
                    .toggleStyle(.checkbox)
                    .font(Theme.Typo.secondary)
                    .disabled(repo.busy != nil || !repo.hasRemote)
                    .help(repo.hasRemote ? "Push the commit to the server right away"
                                         : "The project is not connected to a server — publish it first")

                Spacer(minLength: 0)
            }
            .lineLimit(1)

            HStack(spacing: Theme.Space.s) {
                if let busy = repo.busy {
                    ProgressView().controlSize(.small)
                    Text(busy)
                        .font(Theme.Typo.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                } else {
                    Text(subtitle)
                        .font(Theme.Typo.caption)
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                }

                Spacer(minLength: Theme.Space.s)

                Button(repo.amend ? "Amend" : "Commit") { repo.commit() }
                    .buttonStyle(PrimaryButtonStyle())
                    .fixedSize()
                    .disabled(!repo.canCommit)
                    .keyboardShortcut(.return, modifiers: .command)
                    .help("⌘↩")
            }
        }
    }

    private var subtitle: String {
        let staged = repo.copy.staged.count
        if repo.amend && staged == 0 { return "only the message will change" }
        if staged == 0 { return "nothing staged" }
        return plural(staged, "file", "files") + " staged"
    }

    private func banner(symbol: String, color: Color, title: String, text: String) -> some View {
        HStack(alignment: .top, spacing: Theme.Space.s) {
            Image(systemName: symbol)
                .font(Theme.Typo.body)
                .foregroundStyle(color)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(Theme.Typo.secondary.weight(.semibold))
                    .foregroundStyle(color)
                Text(text)
                    .font(Theme.Typo.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(Theme.Space.s)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.xs, style: .continuous)
            .fill(color.opacity(0.10)))
    }
}
