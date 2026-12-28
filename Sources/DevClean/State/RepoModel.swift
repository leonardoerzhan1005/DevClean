import Foundation
import SwiftUI

/// State of the "Repository" screen: one open working copy.
///
/// A separate model rather than another hundred fields in `AppModel`: the client has its own
/// rhythm — it re-reads the status after every action while the rest of the
/// app is busy scanning the disk.
@MainActor
final class RepoModel: ObservableObject {

    /// The open repository. `nil` — the screen is empty, a project has to be picked.
    @Published private(set) var url: URL? = nil
    @Published private(set) var name: String = ""

    @Published private(set) var copy = GitWorkingCopy()
    @Published private(set) var isLoading = false
    /// Text of the current operation: while it is not nil, the buttons are disabled.
    @Published private(set) var busy: String? = nil

    /// The selected file — the diff is shown for it.
    @Published var selected: GitFileChange? = nil
    @Published private(set) var diff: GitFileDiff? = nil
    @Published private(set) var isLoadingDiff = false
    /// The hunk being applied right now — to highlight exactly that one.
    @Published private(set) var busyHunk: Int? = nil

    @Published var message = ""
    @Published var amend = false {
        didSet { if amend { fillMessageFromLastCommit() } }
    }
    @Published var pushAfterCommit = false
    /// Whether the repository is connected to at least one server. Without that there is nowhere to push:
    /// it needs publishing, not a push.
    @Published private(set) var hasRemote = true

    /// Result of the last command — shown as a sheet with the full output.
    @Published var log: GitActionLog? = nil
    @Published var identityConfigured = true

    /// Progress line from git: "Writing objects: 47% (8/17)".
    @Published private(set) var busyDetail: String? = nil

    @Published private(set) var branches: [GitBranch] = []
    @Published private(set) var stashes: [GitStashEntry] = []

    /// History is a separate object: it loads in pages and does not have to
    /// be re-read every time a build touches a file.
    let history = RepoHistoryModel()

    enum Tab: String, CaseIterable, Identifiable {
        case changes, history

        var id: String { rawValue }
        var title: String {
            switch self {
            case .changes: return "Changes"
            case .history: return "History"
            }
        }
    }

    @Published var tab: Tab = .changes {
        didSet { if tab == .history { history.loadFirstPageIfNeeded() } }
    }

    var currentBranch: GitBranch? { branches.first { $0.isCurrent } }
    var localBranches: [GitBranch] { branches.filter { !$0.isRemote }.sorted(by: byDate) }
    var remoteBranches: [GitBranch] { branches.filter(\.isRemote).sorted(by: byDate) }

    private func byDate(_ a: GitBranch, _ b: GitBranch) -> Bool {
        (a.lastCommit ?? .distantPast) > (b.lastCommit ?? .distantPast)
    }

    private var repo: GitRepo? { url.map { GitRepo(url: $0) } }
    private var watcher: RepoWatcher? = nil

    // MARK: - Opening

    func open(_ project: DevProject) {
        open(url: project.url, name: project.name)
    }

    func open(url newURL: URL, name newName: String) {
        guard url != newURL else { return }
        watcher = nil
        url = newURL
        name = newName
        copy = GitWorkingCopy()
        diff = nil
        selected = nil
        message = ""
        amend = false
        tab = .changes
        history.attach(GitRepo(url: newURL))
        reload()
        startWatching()
    }

    /// Loading without async — only for the offscreen snapshot (`--snapshot`):
    /// the window lives for a fraction of a second there, and a `Task` result misses the frame.
    func loadSynchronously(_ project: DevProject) {
        url = project.url
        name = project.name
        guard let repo else { return }
        copy = repo.status()
        hasRemote = !repo.remotes().isEmpty
        stashes = repo.stashes()
        branches = repo.branches()
        selected = (copy.unstaged + copy.staged + copy.conflicted).first
        if let file = selected {
            diff = repo.diff(path: file.path, stage: file.stage, untracked: file.isUntracked)
        }
        history.loadSynchronously(repo)
    }

    func close() {
        watcher = nil
        history.attach(nil)
        url = nil
        name = ""
        copy = GitWorkingCopy()
        diff = nil
        selected = nil
    }

    /// The file system changes without us too: a build, a branch switch
    /// in the terminal, a formatter in the editor. A screen that doesn't know about it
    /// lies — so we watch the directory and re-read the status.
    private func startWatching() {
        guard let url else { return }
        watcher = RepoWatcher(url: url) { [weak self] in
            Task { @MainActor in self?.reload(silently: true) }
        }
    }

    // MARK: - Reading state

    func reload(silently: Bool = false) {
        guard let repo else { return }
        if !silently { isLoading = true }
        let selectedNow = selected

        Task.detached(priority: .userInitiated) {
            let status = repo.status()
            let stashes = repo.stashes()
            let branches = repo.branches()
            let hasRemote = !repo.remotes().isEmpty
            let identity = GitActions.identityConfigured()

            await MainActor.run {
                // HEAD moved — so there was a commit, checkout or pull, possibly
                // from the terminal. History won't find out on its own.
                let headChanged = self.copy.headOID != status.headOID

                self.isLoading = false
                self.copy = status
                self.stashes = stashes
                self.branches = branches
                self.hasRemote = hasRemote
                self.identityConfigured = identity
                self.restoreSelection(previous: selectedNow)

                if headChanged && !self.history.commits.isEmpty { self.history.refresh() }
            }
        }
    }

    /// After an action the file list changes, but the selection must stay put:
    /// otherwise the diff jumps to the top of the list after staging one hunk.
    private func restoreSelection(previous: GitFileChange?) {
        let everything = copy.staged + copy.unstaged + copy.conflicted
        if let previous, let same = everything.first(where: { $0.id == previous.id }) {
            selected = same
            loadDiff()
            return
        }
        // The file left its list — for example, it was staged in full.
        if let previous, let moved = everything.first(where: { $0.path == previous.path }) {
            selected = moved
            loadDiff()
            return
        }
        selected = everything.first
        loadDiff()
    }

    func select(_ change: GitFileChange) {
        guard selected?.id != change.id else { return }
        selected = change
        loadDiff()
    }

    func loadDiff() {
        guard let repo, let file = selected else { diff = nil; return }
        isLoadingDiff = true
        let path = file.path
        let stage = file.stage
        let untracked = file.isUntracked

        Task.detached(priority: .userInitiated) {
            let parsed = repo.diff(path: path, stage: stage, untracked: untracked)
            await MainActor.run {
                // While the diff was being read, the user may have selected another file.
                guard self.selected?.path == path, self.selected?.stage == stage else { return }
                self.diff = parsed
                self.isLoadingDiff = false
            }
        }
    }

    // MARK: - Index

    func stage(_ files: [GitFileChange]) {
        perform("Staging") { repo, _ in
            repo.stage(files.map(\.path))
        }
    }

    func unstage(_ files: [GitFileChange]) {
        let hasCommits = !copy.isEmptyRepo
        perform("Unstaging") { repo, _ in
            repo.unstage(files.map(\.path), hasCommits: hasCommits)
        }
    }

    func stageAll() { stage(copy.unstaged) }

    func unstageAll() { unstage(copy.staged) }

    // MARK: - Hunks

    func stageHunk(_ hunk: GitHunk) {
        applyHunk(hunk, reverse: false, title: "Staging hunk", toIndex: true)
    }

    func unstageHunk(_ hunk: GitHunk) {
        applyHunk(hunk, reverse: true, title: "Unstaging hunk", toIndex: true)
    }

    /// Discarding one hunk in the working copy is the only irreversible action
    /// on the screen, so it is called only after confirmation in the UI.
    func discardHunk(_ hunk: GitHunk) {
        applyHunk(hunk, reverse: true, title: "Discarding hunk", toIndex: false)
    }

    private func applyHunk(_ hunk: GitHunk, reverse: Bool, title: String, toIndex: Bool) {
        guard let repo, let file = selected, let diff else { return }
        guard let patch = GitPatch.make(file: diff, hunks: [hunk.index], reverse: reverse) else { return }
        guard busy == nil else { return }

        busy = title
        busyHunk = hunk.index
        let untracked = file.isUntracked
        let path = file.path

        Task.detached(priority: .userInitiated) {
            // Git does not see a new file in the diff until it is declared in the index.
            if untracked && toIndex && !reverse {
                repo.intentToAdd([path])
            }
            let result = toIndex
                ? repo.applyToIndex(patch: patch, reverse: reverse)
                : repo.applyToWorktree(patch: patch, reverse: reverse)

            await MainActor.run {
                self.busy = nil
                self.busyHunk = nil
                self.finish(title: title, result: result, showOnSuccess: false)
                self.reload(silently: true)
            }
        }
    }

    // MARK: - Discarding changes

    /// Changes go into the stash, not under the knife: `git stash pop` brings them back in full.
    func stashAway(_ files: [GitFileChange]) {
        guard !files.isEmpty else { return }
        let paths = files.map(\.path)
        let label = files.count == 1 ? files[0].name : "\(files.count) files"
        perform("Stashing changes") { repo, _ in
            repo.stashAway(paths, message: "DevClean: stashed changes · \(label)")
        }
    }

    // MARK: - Commit

    var canCommit: Bool {
        guard busy == nil, identityConfigured else { return false }
        guard copy.conflicted.isEmpty, copy.operationInProgress == nil else { return false }
        guard !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        return !copy.staged.isEmpty || amend
    }

    /// Secrets among what is about to go into the commit.
    var stagedSecrets: [String] { GitSecrets.suspicious(copy.staged.map(\.path)) }

    func commit() {
        guard canCommit, let repo else { return }
        let text = message
        let isAmend = amend
        let alsoPush = pushAfterCommit && hasRemote
        let branch = copy.branch
        let needsUpstream = !copy.hasUpstream

        busy = isAmend ? "Amending commit" : "Creating commit"

        Task.detached(priority: .userInitiated) {
            let committed = repo.commit(message: text, amend: isAmend)
            let shouldPush = committed.ok && alsoPush

            // A push after a commit is one operation for the user, so
            // its output is shared too: otherwise a successful commit with a failed push
            // looks like success.
            let pushed = shouldPush
                ? repo.push(branch: branch, setUpstream: needsUpstream, force: false)
                : nil

            let result = pushed.map {
                ShellResult(status: $0.status,
                            out: committed.out + "\n" + $0.out,
                            err: committed.err + "\n" + $0.err)
            } ?? committed
            let title = shouldPush
                ? (isAmend ? "Amend and push" : "Commit and push")
                : (isAmend ? "Amend commit" : "Commit")
            let ssh = pushed.flatMap { $0.ok ? nil
                : GitActions.sshAlternative(remote: repo.originURL(), output: $0.out + $0.err) }

            await MainActor.run {
                self.busy = nil
                if result.ok {
                    self.message = ""
                    self.amend = false
                }
                self.finish(title: title, result: result, showOnSuccess: !result.ok || alsoPush, sshRemote: ssh)
                self.reload(silently: true)
            }
        }
    }

    private func fillMessageFromLastCommit() {
        guard let repo, message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        Task.detached(priority: .userInitiated) {
            let previous = repo.lastCommitMessage()
            await MainActor.run {
                guard self.amend, let previous, !previous.isEmpty,
                      self.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                self.message = previous
            }
        }
    }

    // MARK: - Network

    func push(force: Bool = false) {
        guard hasRemote else {
            log = GitActionLog(title: "Nowhere to push", project: name, success: false,
                               log: "The project is not connected to any server yet. Click “Publish…” to choose GitHub, GitLab or a custom address.")
            return
        }
        let branch = copy.branch
        let needsUpstream = !copy.hasUpstream
        perform(force ? "Force pushing" : "Pushing to the server",
                showOnSuccess: true) { repo, progress in
            repo.push(branch: branch, setUpstream: needsUpstream, force: force, progress: progress)
        }
    }

    func fetch() {
        // fetch does not touch HEAD but changes the origin/* labels in history.
        perform("Fetching from the server", refreshesHistory: true) { repo, progress in
            repo.fetch(progress: progress)
        }
    }

    /// Fast-forward only: a plain pull quietly creates a merge commit,
    /// and this screen has nothing to deal with one yet.
    func pull() {
        // reload re-reads history itself: HEAD moves after a pull.
        perform("Pulling changes", showOnSuccess: true) { repo, progress in
            repo.pull(progress: progress)
        }
    }

    // MARK: - Branches

    func checkout(_ branch: GitBranch) {
        perform("Switching to \(branch.shortName)") { repo, _ in
            repo.checkout(branch)
        }
    }

    func createBranch(_ name: String, checkout: Bool) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        // A new branch does not change what HEAD contains, but it changes the labels
        // on commits — they show in the list right away.
        perform("Creating branch \(clean)", refreshesHistory: true) { repo, _ in
            repo.createBranch(clean, checkout: checkout)
        }
    }

    /// Without `force` git itself refuses to delete a branch with unmerged commits —
    /// and that is the right refusal, we just show it.
    func deleteBranch(_ branch: GitBranch, force: Bool) {
        perform("Deleting branch \(branch.name)") { repo, _ in
            repo.deleteBranch(branch, force: force)
        }
    }

    // MARK: - Stash

    func popStash(_ entry: GitStashEntry) {
        perform("Restoring \(entry.name)") { repo, _ in repo.popStash(entry) }
    }

    func dropStash(_ entry: GitStashEntry) {
        perform("Deleting \(entry.name)") { repo, _ in repo.dropStash(entry) }
    }

    // MARK: - Shared operation flow

    private func perform(_ title: String,
                         showOnSuccess: Bool = false,
                         refreshesHistory: Bool = false,
                         _ body: @escaping @Sendable (GitRepo, @escaping @Sendable (String) -> Void) -> ShellResult) {
        guard let repo, busy == nil else { return }
        busy = title
        busyDetail = nil

        Task.detached(priority: .userInitiated) {
            // Progress comes from the background stderr reader — the main thread
            // hands it to the screen, otherwise SwiftUI would update from anywhere.
            let result = body(repo) { line in
                Task { @MainActor in self.busyDetail = line }
            }
            // https was refused — check whether this Mac is connected to the server over SSH.
            let ssh = result.ok ? nil
                : GitActions.sshAlternative(remote: repo.originURL(), output: result.out + result.err)

            await MainActor.run {
                self.busy = nil
                self.busyDetail = nil
                self.finish(title: title, result: result, showOnSuccess: showOnSuccess, sshRemote: ssh)
                self.reload(silently: true)
                // History re-reads itself if HEAD moved; the flag is needed where
                // only the labels change — after a fetch, for example.
                if refreshesHistory && !self.history.commits.isEmpty { self.history.refresh() }
            }
        }
    }

    /// Successful commands stay quiet — the output sheet comes up only where
    /// the user has something to read: an error or the server's reply to a push.
    private func finish(title: String, result: ShellResult, showOnSuccess: Bool, sshRemote: String? = nil) {
        let raw = (result.out + "\n" + result.err).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.ok || showOnSuccess else { return }

        var text = raw
        if !result.ok, let hint = GitErrorHint.explain(raw) {
            text = hint + "\n\n" + raw
        }
        log = GitActionLog(title: title, project: name,
                           success: result.ok, log: text, url: nil, sshRemote: sshRemote)
    }

    /// Switch the project's address to SSH and push again. If that fails too, the previous address comes back.
    func switchToSSHAndPush(_ address: String) {
        guard let folder = url else { return }
        perform("Switching to SSH and pushing", showOnSuccess: true) { _, progress in
            GitActions.switchRemoteAndPush(at: folder, to: address, onErrorLine: progress)
        }
    }
}
