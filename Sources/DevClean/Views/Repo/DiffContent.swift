import SwiftUI

/// Diff rendering: hunks, line numbers, highlighting of added and removed lines.
///
/// The same view shows both working-copy changes and the contents
/// of a commit from history. The only difference is the buttons next to the hunk header —
/// so they come from outside.
struct DiffContentView<Actions: View>: View {
    var diff: GitFileDiff?
    var isLoading: Bool = false
    var emptyNote: String = "No changes."
    @ViewBuilder var actions: (GitHunk) -> Actions

    /// A cap on rendering: nobody reads a forty-thousand-line diff,
    /// and it hangs the window for good.
    private let lineLimit = 4000

    var body: some View {
        if isLoading && diff == nil {
            VStack {
                Spacer()
                ProgressView().controlSize(.small)
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else if let diff, diff.isBinary {
            DiffNote(text: "Binary file — nothing to show.")
        } else if let diff, diff.hunks.isEmpty {
            DiffNote(text: emptyNote)
        } else if let diff {
            let total = diff.hunks.reduce(0) { $0 + $1.lines.count }
            AdaptiveScrollView {
                LazyVStack(alignment: .leading, spacing: Theme.Space.m) {
                    ForEach(visible(diff, capped: total > lineLimit)) { hunk in
                        block(hunk)
                    }
                    if total > lineLimit {
                        DiffNote(text: "This diff is \(total) lines long and is not shown in full. "
                                 + "Changes like this are easier to review in an editor.")
                    }
                }
                .padding(Theme.Space.m)
            }
        } else {
            DiffNote(text: "Could not get the diff.")
        }
    }

    private func visible(_ diff: GitFileDiff, capped: Bool) -> [GitHunk] {
        guard capped else { return diff.hunks }
        var result: [GitHunk] = []
        var lines = 0
        for hunk in diff.hunks {
            result.append(hunk)
            lines += hunk.lines.count
            if lines > lineLimit { break }
        }
        return result
    }

    private func block(_ hunk: GitHunk) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.Space.s) {
                Text(hunk.header)
                    .font(Theme.Typo.mono)
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: Theme.Space.s)
                actions(hunk)
            }
            .padding(.horizontal, Theme.Space.s)
            .padding(.vertical, 5)
            .background(Theme.cardHover.opacity(0.5))

            ForEach(hunk.lines) { line in
                DiffLineRow(line: line)
            }
        }
        .background(RoundedRectangle(cornerRadius: Theme.Radius.xs, style: .continuous)
            .fill(Theme.card.opacity(0.5)))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.xs, style: .continuous)
            .strokeBorder(Theme.stroke, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.xs, style: .continuous))
    }
}

struct DiffLineRow: View {
    var line: GitDiffLine

    var body: some View {
        HStack(spacing: 0) {
            number(line.oldLine)
            number(line.newLine)
            Text(line.kind == .noNewline ? "\\ No newline at end of file" : line.patchLine)
                .font(Theme.Typo.mono)
                .foregroundStyle(textColor)
                .textSelection(.enabled)
                .padding(.leading, Theme.Space.xs)
                .padding(.vertical, 0.5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .background(background)
    }

    private func number(_ value: Int?) -> some View {
        Text(value.map(String.init) ?? "")
            .font(Theme.Typo.mono)
            .foregroundStyle(Theme.textTertiary.opacity(0.7))
            .frame(width: 38, alignment: .trailing)
            .padding(.trailing, 4)
    }

    private var textColor: Color {
        switch line.kind {
        case .addition: return Theme.good
        case .deletion: return Theme.danger
        case .context: return Theme.textSecondary
        case .noNewline: return Theme.textTertiary
        }
    }

    private var background: Color {
        switch line.kind {
        case .addition: return Theme.good.opacity(0.10)
        case .deletion: return Theme.danger.opacity(0.10)
        default: return .clear
        }
    }
}

/// A note in place of a diff: binary file, empty commit, truncated diff.
struct DiffNote: View {
    var text: String

    var body: some View {
        VStack {
            Text(text)
                .font(Theme.Typo.secondary)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(Theme.Space.xl)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

/// A button next to the hunk header: "Stage hunk", "Unstage", "Discard".
struct HunkButton: View {
    var title: String
    var symbol: String
    var tint: Color = Theme.accent
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 9, weight: .bold))
                Text(title).font(Theme.Typo.caption)
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(Capsule().fill(tint.opacity(0.12)))
        }
        .buttonStyle(.plain)
    }
}

/// The file status letter in the shared palette: "M" blue, "D" red, "A" green.
struct ChangeLetter: View {
    var kind: GitChangeKind

    var body: some View {
        Text(kind.letter)
            .font(Theme.Typo.mono.weight(.bold))
            .foregroundStyle(Theme.changeColor(kind))
            .frame(width: 12)
    }
}

extension Theme {
    static func changeColor(_ kind: GitChangeKind) -> Color {
        switch kind {
        case .added, .untracked: return good
        case .deleted: return danger
        case .modified, .typeChanged: return accent
        case .renamed, .copied: return violet
        case .conflicted: return danger
        }
    }
}
