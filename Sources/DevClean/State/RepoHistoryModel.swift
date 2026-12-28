import Foundation
import SwiftUI

/// History of the open repository: the commit list, the graph and the contents
/// of the selected commit.
///
/// A separate object rather than fields in `RepoModel`: history loads in pages
/// and lives its own life, while the working copy is re-read at every twitch
/// of the file system. Mixing them means redrawing a list of a thousand
/// commits every time a build touches one file.
@MainActor
final class RepoHistoryModel: ObservableObject {

    /// How many commits we fetch at a time. The screen shows dozens,
    /// and a git call costs the same — take extra for scrolling.
    static let pageSize = 150

    @Published private(set) var commits: [GitCommit] = []
    @Published private(set) var rows: [GitGraphRow] = []
    @Published private(set) var isLoading = false
    @Published private(set) var reachedEnd = false

    @Published private(set) var selected: GitCommit? = nil
    @Published private(set) var files: [GitCommitFile] = []
    @Published private(set) var selectedFile: GitCommitFile? = nil
    @Published private(set) var diff: GitFileDiff? = nil
    @Published private(set) var isLoadingDetail = false

    private var repo: GitRepo? = nil
    /// A page loads in the background; until it returns, we don't start a second one.
    private var loading = false

    func attach(_ repo: GitRepo?) {
        self.repo = repo
        commits = []
        rows = []
        selected = nil
        files = []
        selectedFile = nil
        diff = nil
        reachedEnd = false
    }

    /// Re-read history from the start — after a commit, checkout or pull.
    func refresh() {
        guard repo != nil else { return }
        let keep = selected?.oid
        commits = []
        rows = []
        reachedEnd = false
        load(reset: true, restore: keep)
    }

    func loadFirstPageIfNeeded() {
        guard commits.isEmpty, !loading, !reachedEnd else { return }
        load(reset: true, restore: nil)
    }

    func loadMore() {
        guard !loading, !reachedEnd, !commits.isEmpty else { return }
        load(reset: false, restore: nil)
    }

    private func load(reset: Bool, restore: String?) {
        guard let repo else { return }
        loading = true
        isLoading = true
        let skip = reset ? 0 : commits.count
        let limit = Self.pageSize

        Task.detached(priority: .userInitiated) {
            let page = repo.commits(skip: skip, limit: limit)

            await MainActor.run {
                self.loading = false
                self.isLoading = false
                if reset { self.commits = page } else { self.commits += page }
                // Lanes are computed over the whole list at once: a branch that started
                // on the first page must continue on the second.
                self.rows = GitGraphLayout.build(self.commits)
                self.reachedEnd = page.count < limit

                if let restore, let same = self.commits.first(where: { $0.oid == restore }) {
                    self.select(same)
                } else if self.selected == nil, let first = self.commits.first {
                    self.select(first)
                }
            }
        }
    }

    // MARK: - Selected commit

    func select(_ commit: GitCommit) {
        selected = commit
        files = []
        selectedFile = nil
        diff = nil
        guard let repo else { return }
        isLoadingDetail = true

        Task.detached(priority: .userInitiated) {
            let files = repo.files(of: commit)
            await MainActor.run {
                guard self.selected?.oid == commit.oid else { return }
                self.files = files
                self.isLoadingDetail = false
                if let first = files.first { self.select(file: first) }
            }
        }
    }

    func select(file: GitCommitFile) {
        guard let repo, let commit = selected else { return }
        selectedFile = file
        diff = nil

        Task.detached(priority: .userInitiated) {
            let parsed = repo.diff(of: commit, path: file.path)
            await MainActor.run {
                guard self.selected?.oid == commit.oid,
                      self.selectedFile?.path == file.path else { return }
                self.diff = parsed
            }
        }
    }

    /// Synchronous load for the offscreen snapshot.
    func loadSynchronously(_ repo: GitRepo) {
        self.repo = repo
        commits = repo.commits(skip: 0, limit: 40)
        rows = GitGraphLayout.build(commits)
        reachedEnd = true
        guard let first = commits.first else { return }
        selected = first
        files = repo.files(of: first)
        selectedFile = files.first
        if let file = files.first {
            diff = repo.diff(of: first, path: file.path)
        }
    }
}
