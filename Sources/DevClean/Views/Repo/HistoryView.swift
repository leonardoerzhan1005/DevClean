import SwiftUI

/// Commit history with the graph on the left and the selected commit's contents on the right.
struct HistoryView: View {
    @ObservedObject var repo: RepoModel
    @ObservedObject var history: RepoHistoryModel

    var body: some View {
        HStack(spacing: Theme.Space.l) {
            commitList
                .frame(width: 430)
            detail
        }
        .onAppear { history.loadFirstPageIfNeeded() }
    }

    // MARK: Commit list

    private var commitList: some View {
        VStack(spacing: 0) {
            if history.commits.isEmpty {
                if history.isLoading {
                    VStack { Spacer(); ProgressView().controlSize(.small); Spacer() }
                } else {
                    DiffNote(text: repo.copy.isEmptyRepo
                             ? "This repository has no commits yet."
                             : "History is empty.")
                }
            } else {
                AdaptiveScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(history.commits.enumerated()), id: \.element.id) { index, commit in
                            row(commit, graph: index < history.rows.count ? history.rows[index] : GitGraphRow())
                                .onAppear {
                                    // Load the next page when less than a screen
                                    // is left before the end.
                                    // LazyVStack calls onAppear in the middle of layout, and
                                    // loadMore sets `isLoading` right away — defer
                                    // to the next tick so nothing is published during
                                    // a view update.
                                    if index >= history.commits.count - 10 {
                                        Task { @MainActor in history.loadMore() }
                                    }
                                }
                        }
                        if history.isLoading {
                            ProgressView().controlSize(.small).padding(Theme.Space.m)
                        }
                    }
                }
                .scrollIndicators(.never)
            }
        }
        .frame(maxHeight: .infinity)
        .background(GlassPanel(radius: Theme.Radius.m))
    }

    private func row(_ commit: GitCommit, graph: GitGraphRow) -> some View {
        let isSelected = history.selected?.oid == commit.oid

        return HStack(spacing: Theme.Space.s) {
            CommitGraphCell(row: graph, isMerge: commit.isMerge)
                .frame(height: Self.rowHeight)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    ForEach(commit.refs) { ref in
                        RefBadge(ref: ref)
                    }
                    Text(commit.subject.isEmpty ? "(no title)" : commit.subject)
                        .font(Theme.Typo.body)
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1).truncationMode(.tail)
                }
                HStack(spacing: 5) {
                    Text(commit.authorName)
                        .font(Theme.Typo.caption)
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                    Text("·").font(Theme.Typo.caption).foregroundStyle(Theme.textTertiary)
                    Text(commit.date.relativeText)
                        .font(Theme.Typo.caption)
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            Spacer(minLength: Theme.Space.xs)

            Text(commit.shortOID)
                .font(Theme.Typo.mono)
                .foregroundStyle(Theme.textTertiary.opacity(0.8))
        }
        .padding(.horizontal, Theme.Space.s)
        .frame(height: Self.rowHeight)
        .contentShape(Rectangle())
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.xs, style: .continuous)
                .fill(isSelected ? Theme.accent.opacity(0.16) : .clear)
                .padding(.horizontal, 3)
        )
        .onTapGesture { history.select(commit) }
    }

    static let rowHeight: CGFloat = 38

    // MARK: Commit contents

    @ViewBuilder
    private var detail: some View {
        VStack(spacing: 0) {
            if let commit = history.selected {
                commitHeader(commit)
                Divider().overlay(Theme.separator)
                fileStrip
                Divider().overlay(Theme.separator)
                DiffContentView(diff: history.diff,
                                isLoading: history.selectedFile != nil && history.diff == nil,
                                emptyNote: "This file has no text diff.") { _ in
                    EmptyView()
                }
            } else {
                EmptyStateView(symbol: "clock.arrow.circlepath",
                               title: "Select a commit",
                               message: "The current branch's history is on the left. Click a commit to see what changed in it.")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(GlassPanel(radius: Theme.Radius.m))
    }

    private func commitHeader(_ commit: GitCommit) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: Theme.Space.s) {
                Text(commit.subject.isEmpty ? "(no title)" : commit.subject)
                    .font(Theme.Typo.row)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(2)
                Spacer(minLength: Theme.Space.s)
                if commit.isMerge {
                    Pill(text: "merge", color: Theme.violet, symbol: "arrow.triangle.merge")
                }
                Text(commit.shortOID)
                    .font(Theme.Typo.mono)
                    .foregroundStyle(Theme.textSecondary)
                    .textSelection(.enabled)
            }

            HStack(spacing: 6) {
                Text(commit.authorName)
                    .font(Theme.Typo.caption)
                    .foregroundStyle(Theme.textSecondary)
                Text(commit.authorEmail)
                    .font(Theme.Typo.caption)
                    .foregroundStyle(Theme.textTertiary)
                Text("·").font(Theme.Typo.caption).foregroundStyle(Theme.textTertiary)
                Text(commit.date.formatted(date: .abbreviated, time: .shortened))
                    .font(Theme.Typo.caption)
                    .foregroundStyle(Theme.textTertiary)
            }

            if !commit.body.isEmpty {
                Text(commit.body)
                    .font(Theme.Typo.secondary)
                    .foregroundStyle(Theme.textSecondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineLimit(6)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.Space.m)
        .padding(.vertical, Theme.Space.s)
    }

    /// The commit's files as a horizontal strip: a vertical list would take
    /// half the height from the diff, and a commit usually has three files, not thirty.
    private var fileStrip: some View {
        AdaptiveScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Space.xs) {
                ForEach(history.files) { file in
                    let isSelected = history.selectedFile?.path == file.path
                    HStack(spacing: 5) {
                        ChangeLetter(kind: file.kind)
                        Text(file.name)
                            .font(Theme.Typo.secondary)
                            .foregroundStyle(isSelected ? Theme.textPrimary : Theme.textSecondary)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, Theme.Space.s)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(isSelected ? Theme.accent.opacity(0.18) : Theme.cardHover.opacity(0.5)))
                    .contentShape(Capsule())
                    .onTapGesture { history.select(file: file) }
                    .help(file.displayPath)
                }
                if history.files.isEmpty && !history.isLoadingDetail {
                    Text("This commit changes no files.")
                        .font(Theme.Typo.caption)
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            .padding(.horizontal, Theme.Space.m)
            .padding(.vertical, Theme.Space.s)
        }
    }
}

// MARK: - Graph

/// One graph row: passing lanes, lines to parents and the commit dot.
struct CommitGraphCell: View {
    var row: GitGraphRow
    var isMerge: Bool

    private let laneWidth: CGFloat = 13
    private var lanes: Int { min(row.width, GitGraphLayout.maxLanes) }

    var body: some View {
        Canvas { context, size in
            let middle = size.height / 2
            func x(_ lane: Int) -> CGFloat {
                CGFloat(min(lane, GitGraphLayout.maxLanes - 1)) * laneWidth + laneWidth / 2
            }
            func color(_ lane: Int) -> Color {
                Theme.mapPalette[abs(lane) % Theme.mapPalette.count]
            }
            func stroke(_ path: Path, _ lane: Int) {
                context.stroke(path, with: .color(color(lane)), lineWidth: 1.6)
            }

            // Lanes that simply pass by this row.
            for lane in row.lanesIn where lane != row.lane && row.lanesOut.contains(lane)
                && !row.merging.contains(lane) {
                var path = Path()
                path.move(to: CGPoint(x: x(lane), y: 0))
                path.addLine(to: CGPoint(x: x(lane), y: size.height))
                stroke(path, lane)
            }

            // Lanes converging into this commit from above.
            for lane in row.merging {
                var path = Path()
                path.move(to: CGPoint(x: x(lane), y: 0))
                path.addLine(to: CGPoint(x: x(row.lane), y: middle))
                stroke(path, lane)
            }

            // The commit's own lane arriving from above.
            if row.lanesIn.contains(row.lane) {
                var path = Path()
                path.move(to: CGPoint(x: x(row.lane), y: 0))
                path.addLine(to: CGPoint(x: x(row.lane), y: middle))
                stroke(path, row.lane)
            }

            // Lines down to the parents.
            for edge in row.edges {
                var path = Path()
                path.move(to: CGPoint(x: x(edge.from), y: middle))
                path.addLine(to: CGPoint(x: x(edge.to), y: size.height))
                stroke(path, edge.to)
            }

            // The commit dot. A merge gets a ring so it can be seen
            // without reading the title.
            let dot = CGRect(x: x(row.lane) - 4, y: middle - 4, width: 8, height: 8)
            if isMerge {
                context.stroke(Path(ellipseIn: dot), with: .color(color(row.lane)), lineWidth: 2)
            } else {
                context.fill(Path(ellipseIn: dot), with: .color(color(row.lane)))
            }
        }
        .frame(width: max(laneWidth, CGFloat(lanes) * laneWidth))
    }
}

/// A branch or tag label next to the commit title.
struct RefBadge: View {
    var ref: GitRef

    var body: some View {
        Text(ref.name)
            .font(Theme.Typo.caption)
            .foregroundStyle(color)
            .lineLimit(1)
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(Capsule().fill(color.opacity(0.15)))
    }

    private var color: Color {
        switch ref.kind {
        case .head: return Theme.good
        case .local: return Theme.accent
        case .remote: return Theme.teal
        case .tag: return Theme.warn
        }
    }
}
