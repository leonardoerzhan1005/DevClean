import XCTest
@testable import DevClean

/// Checks on a real repository: parsers can be fooled by made-up
/// input, but `git apply` cannot. The client's whole path runs here:
/// edit → pick a hunk → index → commit.
final class GitRepoTests: XCTestCase {

    private var root: URL!
    private var repo: GitRepo!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("devclean-git-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        repo = GitRepo(url: root)

        try XCTSkipUnless(ToolLocator.path(for: "git") != nil, "git not found")
        XCTAssertTrue(repo.run(["init", "-b", "main"]).ok)
        // Name and email are local: the machine's global config must not be touched.
        repo.run(["config", "user.name", "DevClean Tests"])
        repo.run(["config", "user.email", "tests@devclean.local"])
        repo.run(["config", "commit.gpgsign", "false"])
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    // MARK: Helpers

    private func write(_ name: String, _ lines: [String]) {
        let url = root.appendingPathComponent(name)
        try? lines.joined(separator: "\n").appending("\n").write(to: url, atomically: true, encoding: .utf8)
    }

    private func read(_ name: String) -> String {
        (try? String(contentsOf: root.appendingPathComponent(name), encoding: .utf8)) ?? ""
    }

    private var numbers: [String] { (1...12).map { "line \($0)" } }

    private func commitInitial() {
        write("a.txt", numbers)
        XCTAssertTrue(repo.stage(["a.txt"]).ok)
        XCTAssertTrue(repo.commit(message: "First commit", amend: false).ok)
    }

    // MARK: State

    func testStatusOfFreshRepository() {
        let copy = repo.status()

        XCTAssertTrue(copy.isEmptyRepo)
        XCTAssertEqual(copy.branch, "main")
        XCTAssertTrue(copy.isClean)
        XCTAssertNil(copy.operationInProgress)
    }

    func testUntrackedThenStagedThenCommitted() {
        write("readme.md", ["こんにちは"])

        var copy = repo.status()
        XCTAssertEqual(copy.unstaged.map(\.kind), [.untracked])
        XCTAssertFalse(copy.canCommit)

        XCTAssertTrue(repo.stage(["readme.md"]).ok)
        copy = repo.status()
        XCTAssertEqual(copy.staged.map(\.kind), [.added])
        XCTAssertTrue(copy.unstaged.isEmpty)
        XCTAssertTrue(copy.canCommit)

        XCTAssertTrue(repo.commit(message: "Café title\n\nAnd a naïve commit body", amend: false).ok)
        XCTAssertTrue(repo.status().isClean)
        XCTAssertEqual(repo.lastCommitMessage(), "Café title\n\nAnd a naïve commit body")
    }

    func testUnstageInRepositoryWithoutCommits() {
        write("a.txt", ["one"])
        repo.stage(["a.txt"])

        XCTAssertTrue(repo.unstage(["a.txt"], hasCommits: false).ok)

        let copy = repo.status()
        XCTAssertTrue(copy.staged.isEmpty)
        XCTAssertEqual(copy.unstaged.map(\.kind), [.untracked])
    }

    // MARK: Hunks

    /// The client's main scenario: two unrelated edits in one file,
    /// and only one must go into the commit.
    func testStagesSingleHunkAndLeavesTheOther() throws {
        commitInitial()

        var lines = numbers
        lines[0] = "FIRST édit"
        lines[11] = "SECOND édit"
        write("a.txt", lines)

        let diff = try XCTUnwrap(repo.diff(path: "a.txt", stage: .worktree))
        XCTAssertEqual(diff.hunks.count, 2, "two edits at the ends of the file must give two hunks")

        let patch = try XCTUnwrap(GitPatch.make(file: diff, hunks: [0]))
        let applied = repo.applyToIndex(patch: patch, reverse: false)
        XCTAssertTrue(applied.ok, applied.err)

        // The file is now both in the index and in the working copy — with different content.
        let copy = repo.status()
        XCTAssertEqual(copy.staged.map(\.path), ["a.txt"])
        XCTAssertEqual(copy.unstaged.map(\.path), ["a.txt"])

        let staged = try XCTUnwrap(repo.diff(path: "a.txt", stage: .index))
        XCTAssertEqual(staged.hunks.count, 1)
        XCTAssertTrue(staged.hunks[0].lines.contains { $0.text == "FIRST édit" })
        XCTAssertFalse(staged.hunks[0].lines.contains { $0.text == "SECOND édit" })

        XCTAssertTrue(repo.commit(message: "Only the first edit", amend: false).ok)

        // The second edit stayed in the working copy and waits for its own commit.
        let after = repo.status()
        XCTAssertEqual(after.staged.count, 0)
        XCTAssertEqual(after.unstaged.map(\.path), ["a.txt"])
        XCTAssertTrue(read("a.txt").contains("SECOND édit"))
    }

    /// The reverse operation: a hunk staged by mistake is removed from the index,
    /// while the edit stays in the file.
    func testUnstagesHunkKeepingChangeInWorktree() throws {
        commitInitial()

        var lines = numbers
        lines[0] = "édit at the top"
        lines[11] = "édit at the bottom"
        write("a.txt", lines)
        XCTAssertTrue(repo.stage(["a.txt"]).ok)

        let staged = try XCTUnwrap(repo.diff(path: "a.txt", stage: .index))
        XCTAssertEqual(staged.hunks.count, 2)

        let patch = try XCTUnwrap(GitPatch.make(file: staged, hunks: [1], reverse: true))
        let applied = repo.applyToIndex(patch: patch, reverse: true)
        XCTAssertTrue(applied.ok, applied.err)

        let left = try XCTUnwrap(repo.diff(path: "a.txt", stage: .index))
        XCTAssertEqual(left.hunks.count, 1)
        XCTAssertTrue(left.hunks[0].lines.contains { $0.text == "édit at the top" })

        // In the file on disk both edits are in place.
        XCTAssertTrue(read("a.txt").contains("édit at the bottom"))
    }

    func testDiscardsHunkFromWorktree() throws {
        commitInitial()

        var lines = numbers
        lines[0] = "this stays, voilà"
        lines[11] = "this goes, adiós"
        write("a.txt", lines)

        let diff = try XCTUnwrap(repo.diff(path: "a.txt", stage: .worktree))
        let patch = try XCTUnwrap(GitPatch.make(file: diff, hunks: [1], reverse: true))
        let applied = repo.applyToWorktree(patch: patch, reverse: true)
        XCTAssertTrue(applied.ok, applied.err)

        XCTAssertTrue(read("a.txt").contains("this stays, voilà"))
        XCTAssertFalse(read("a.txt").contains("this goes, adiós"))
    }

    /// git does not show a new file in the diff until it is declared in the index —
    /// so partial staging starts with `--intent-to-add`.
    func testPartiallyStagesUntrackedFile() throws {
        commitInitial()
        write("new.txt", ["一", "二", "三", "四", "五", "六",
                          "七", "八", "九", "十"])

        XCTAssertNil(repo.diff(path: "new.txt", stage: .worktree)?.hunks.first?.lines.first,
                     "before intent-to-add a plain diff does not see the file")

        XCTAssertTrue(repo.intentToAdd(["new.txt"]).ok)
        let diff = try XCTUnwrap(repo.diff(path: "new.txt", stage: .worktree))
        let patch = try XCTUnwrap(GitPatch.make(file: diff, hunks: [0]))
        let applied = repo.applyToIndex(patch: patch, reverse: false)
        XCTAssertTrue(applied.ok, applied.err)

        XCTAssertEqual(repo.status().staged.map(\.path), ["new.txt"])
    }

    // MARK: Discard and housekeeping

    func testStashAwayHidesChangesAndKeepsThemRecoverable() {
        commitInitial()
        write("a.txt", ["it is all wrong, señor"])

        let result = repo.stashAway(["a.txt"], message: "DevClean: test")
        XCTAssertTrue(result.ok, result.err)

        XCTAssertTrue(repo.status().isClean)
        XCTAssertEqual(repo.stashes().count, 1)

        // The edit can be brought back — that is the whole point of discarding through stash.
        XCTAssertTrue(repo.run(["stash", "pop"]).ok)
        XCTAssertTrue(read("a.txt").contains("it is all wrong, señor"))
    }

    func testAmendReplacesLastCommit() {
        commitInitial()
        write("a.txt", numbers + ["one more line"])
        repo.stage(["a.txt"])

        XCTAssertTrue(repo.commit(message: "Corrected title, déjà vu", amend: true).ok)

        XCTAssertEqual(repo.lastCommitMessage(), "Corrected title, déjà vu")
        XCTAssertEqual(repo.run(["rev-list", "--count", "HEAD"]).trimmedOut, "1")
    }

    func testDetectsMergeInProgress() {
        commitInitial()
        repo.run(["checkout", "-b", "other"])
        write("a.txt", ["conflicting version"])
        repo.stage(["a.txt"])
        repo.commit(message: "Branch", amend: false)

        repo.run(["checkout", "main"])
        write("a.txt", ["another conflicting version"])
        repo.stage(["a.txt"])
        repo.commit(message: "Main", amend: false)

        // The merge conflicts on purpose — the unfinished state is exactly what we need.
        repo.run(["merge", "other"])

        let copy = repo.status()
        XCTAssertEqual(copy.operationInProgress, .merge)
        XCTAssertFalse(copy.conflicted.isEmpty)
        XCTAssertFalse(copy.canCommit)
    }

    /// Push without a configured remote must return an error quickly
    /// instead of hanging on a login prompt: that is why git is run
    /// in an environment where there is nobody to ask.
    func testPushWithoutRemoteFailsFast() {
        commitInitial()

        let started = Date()
        let result = repo.push(branch: "main", setUpstream: true, force: false)

        XCTAssertFalse(result.ok)
        XCTAssertLessThan(Date().timeIntervalSince(started), 20,
                          "push without a remote must not wait for the timeout")
    }
}

/// Checks the "screen model → git" link: the commands themselves are covered above;
/// what matters here is that state reaches the UI and is not lost on the way.
@MainActor
final class RepoModelTests: XCTestCase {

    private var root: URL!
    private var model: RepoModel!

    override func setUpWithError() throws {
        try XCTSkipUnless(ToolLocator.path(for: "git") != nil, "git not found")
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("devclean-repomodel-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        let repo = GitRepo(url: root)
        repo.run(["init", "-b", "main"])
        repo.run(["config", "user.name", "DevClean Tests"])
        repo.run(["config", "user.email", "tests@devclean.local"])
        try "première ligne\n".write(to: root.appendingPathComponent("a.txt"),
                                     atomically: true, encoding: .utf8)
        model = RepoModel()
    }

    override func tearDownWithError() throws {
        model.close()
        try? FileManager.default.removeItem(at: root)
    }

    /// Wait until the asynchronous state reload reaches the model.
    private func wait(upTo seconds: TimeInterval = 10,
                      for condition: @escaping () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTFail("state did not change within \(seconds) s")
    }

    func testOpenLoadsStatusAndSelectsFirstFile() async throws {
        model.open(url: root, name: "demo")

        try await wait { !self.model.copy.unstaged.isEmpty }

        XCTAssertEqual(model.copy.branch, "main")
        XCTAssertTrue(model.copy.isEmptyRepo)
        XCTAssertEqual(model.selected?.path, "a.txt")
        XCTAssertFalse(model.canCommit, "no commit is possible without a message and staged changes")
    }

    func testStageThenCommitThroughTheModel() async throws {
        model.open(url: root, name: "demo")
        try await wait { !self.model.copy.unstaged.isEmpty }

        model.stageAll()
        try await wait { !self.model.copy.staged.isEmpty && self.model.copy.unstaged.isEmpty }

        model.message = "Through the model"
        XCTAssertTrue(model.canCommit)

        model.commit()
        try await wait { self.model.copy.isClean }

        XCTAssertEqual(GitRepo(url: root).lastCommitMessage(), "Through the model")
        XCTAssertTrue(model.message.isEmpty, "the message field is cleared after the commit")
        XCTAssertNil(model.log, "a successful commit does not show the output sheet")
    }

    /// Secrets in the index must be visible before the commit, not after publishing.
    func testWarnsAboutStagedSecrets() async throws {
        try "TOKEN=1\n".write(to: root.appendingPathComponent(".env"),
                              atomically: true, encoding: .utf8)
        model.open(url: root, name: "demo")
        try await wait { self.model.copy.unstaged.count == 2 }

        model.stageAll()
        try await wait { self.model.copy.staged.count == 2 }

        XCTAssertEqual(model.stagedSecrets, [".env"])
    }
}

/// History, branches and stash on a real repository.
final class GitHistoryRepoTests: XCTestCase {

    private var root: URL!
    private var repo: GitRepo!

    override func setUpWithError() throws {
        try XCTSkipUnless(ToolLocator.path(for: "git") != nil, "git not found")
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("devclean-history-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        repo = GitRepo(url: root)
        repo.run(["init", "-b", "main"])
        repo.run(["config", "user.name", "DevClean Tests"])
        repo.run(["config", "user.email", "tests@devclean.local"])
        repo.run(["config", "commit.gpgsign", "false"])
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    @discardableResult
    private func commit(_ name: String, _ text: String, message: String) -> ShellResult {
        try? text.write(to: root.appendingPathComponent(name), atomically: true, encoding: .utf8)
        repo.stage([name])
        return repo.commit(message: message, amend: false)
    }

    func testReadsHistoryWithParentsAndRefs() throws {
        commit("a.txt", "one\n", message: "First")
        commit("a.txt", "two\n", message: "Second")
        commit("b.txt", "three\n", message: "Third, café\n\nWith a naïve commit body.")

        let commits = repo.commits(skip: 0, limit: 10)

        XCTAssertEqual(commits.map(\.subject), ["Third, café", "Second", "First"])
        XCTAssertEqual(commits[0].parents, [commits[1].oid])
        XCTAssertTrue(commits[0].body.contains("With a naïve commit body."))
        XCTAssertTrue(commits.last!.parents.isEmpty, "the first commit has no parent")
        XCTAssertTrue(commits[0].refs.contains { $0.kind == .head && $0.name == "main" })
    }

    func testPaginationGivesNextPageWithoutOverlap() {
        for index in 1...5 { commit("a.txt", "\(index)\n", message: "Commit \(index)") }

        let first = repo.commits(skip: 0, limit: 2)
        let second = repo.commits(skip: 2, limit: 2)

        XCTAssertEqual(first.map(\.subject), ["Commit 5", "Commit 4"])
        XCTAssertEqual(second.map(\.subject), ["Commit 3", "Commit 2"])
        XCTAssertTrue(Set(first.map(\.oid)).isDisjoint(with: second.map(\.oid)))
    }

    /// The root commit has no parent, and it has to be compared
    /// with the empty tree — otherwise history starts with an empty screen.
    func testFilesAndDiffOfRootCommit() throws {
        commit("a.txt", "première ligne\n", message: "First")

        let commit = try XCTUnwrap(repo.commits(skip: 0, limit: 1).first)
        let files = repo.files(of: commit)

        XCTAssertEqual(files.map(\.path), ["a.txt"])
        XCTAssertEqual(files[0].kind, .added)

        let diff = try XCTUnwrap(repo.diff(of: commit, path: "a.txt"))
        XCTAssertEqual(diff.additions, 1)
        XCTAssertTrue(diff.hunks[0].lines.contains { $0.text == "première ligne" })
    }

    func testFilesOfMergeCommitCompareWithFirstParent() throws {
        commit("a.txt", "base\n", message: "Base")
        repo.run(["checkout", "-b", "feature"])
        commit("feature.txt", "from the branch\n", message: "Edit on the branch")
        repo.run(["checkout", "main"])
        commit("main.txt", "from main\n", message: "Edit on main")
        let merge = repo.run(["merge", "--no-ff", "-m", "Merge feature", "feature"])
        XCTAssertTrue(merge.ok, merge.err)

        let head = try XCTUnwrap(repo.commits(skip: 0, limit: 1).first)
        XCTAssertTrue(head.isMerge)

        // The merge brought into main what was done on the branch.
        XCTAssertEqual(repo.files(of: head).map(\.path), ["feature.txt"])

        let rows = GitGraphLayout.build(repo.commits(skip: 0, limit: 10))
        XCTAssertEqual(rows[0].edges.count, 2, "a merge has two lines going down")
        XCTAssertTrue(rows[0].edges.contains { $0.isMerge })
    }

    // MARK: Branches

    func testListsBranchesAndMarksCurrent() {
        commit("a.txt", "one\n", message: "First")
        repo.run(["branch", "feature/login"])

        let branches = repo.branches()

        XCTAssertEqual(Set(branches.map(\.name)), ["main", "feature/login"])
        XCTAssertEqual(branches.first { $0.isCurrent }?.name, "main")
        // A slash in the name does not make a branch remote — there is no remote with that name.
        XCTAssertFalse(branches.contains { $0.isRemote })
        XCTAssertEqual(branches.first { $0.name == "main" }?.subject, "First")
    }

    func testCreateCheckoutAndDeleteBranch() throws {
        commit("a.txt", "one\n", message: "First")

        XCTAssertTrue(repo.createBranch("feature", checkout: true).ok)
        XCTAssertEqual(repo.status().branch, "feature")

        let main = try XCTUnwrap(repo.branches().first { $0.name == "main" })
        XCTAssertTrue(repo.checkout(main).ok)
        XCTAssertEqual(repo.status().branch, "main")

        let feature = try XCTUnwrap(repo.branches().first { $0.name == "feature" })
        XCTAssertTrue(repo.deleteBranch(feature, force: false).ok)
        XCTAssertFalse(repo.branches().contains { $0.name == "feature" })
    }

    /// git refuses to delete a branch with unmerged commits — and that is
    /// the right refusal: in the UI it turns into a question to the user.
    func testDeleteRefusesUnmergedBranchWithoutForce() throws {
        commit("a.txt", "one\n", message: "First")
        repo.run(["checkout", "-b", "feature"])
        commit("b.txt", "only here\n", message: "Only on the branch")
        repo.run(["checkout", "main"])

        let feature = try XCTUnwrap(repo.branches().first { $0.name == "feature" })
        XCTAssertFalse(repo.deleteBranch(feature, force: false).ok)
        XCTAssertTrue(repo.deleteBranch(feature, force: true).ok)
    }

    // MARK: Stash

    func testStashListAndPop() throws {
        commit("a.txt", "one\n", message: "First")
        try "edit\n".write(to: root.appendingPathComponent("a.txt"),
                           atomically: true, encoding: .utf8)

        XCTAssertTrue(repo.stashAway(["a.txt"], message: "DevClean: stashed").ok)

        let stashes = repo.stashes()
        XCTAssertEqual(stashes.count, 1)
        XCTAssertEqual(stashes[0].name, "stash@{0}")
        XCTAssertTrue(stashes[0].message.contains("DevClean"))

        XCTAssertTrue(repo.popStash(stashes[0]).ok)
        XCTAssertTrue(repo.stashes().isEmpty)
        XCTAssertEqual(repo.status().unstaged.map(\.path), ["a.txt"])
    }

    func testDropStashRemovesIt() throws {
        commit("a.txt", "one\n", message: "First")
        try "edit\n".write(to: root.appendingPathComponent("a.txt"),
                           atomically: true, encoding: .utf8)
        repo.stashAway(["a.txt"], message: "DevClean: stashed")

        let entry = try XCTUnwrap(repo.stashes().first)
        XCTAssertTrue(repo.dropStash(entry).ok)
        XCTAssertTrue(repo.stashes().isEmpty)
    }

    /// Fetch and pull without a remote must fail fast —
    /// they have nowhere to ask for a login.
    func testFetchWithoutRemoteFailsFast() {
        commit("a.txt", "one\n", message: "First")

        let started = Date()
        XCTAssertFalse(repo.pull().ok)
        XCTAssertLessThan(Date().timeIntervalSince(started), 20)
    }
}

/// Network without the network: a bare repository on disk behaves like origin,
/// so push, fetch and pull are checked in full and without the internet.
final class GitRemoteTests: XCTestCase {

    private var root: URL!
    private var origin: URL!
    private var repo: GitRepo!

    override func setUpWithError() throws {
        try XCTSkipUnless(ToolLocator.path(for: "git") != nil, "git not found")
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("devclean-remote-\(UUID().uuidString)")
        origin = root.appendingPathComponent("origin.git")
        let work = root.appendingPathComponent("work")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)

        Shell.run(GitRepo.gitPath, ["init", "--bare", "-b", "main", origin.path], timeout: 60)

        repo = GitRepo(url: work)
        repo.run(["init", "-b", "main"])
        repo.run(["config", "user.name", "DevClean Tests"])
        repo.run(["config", "user.email", "tests@devclean.local"])
        repo.run(["remote", "add", "origin", origin.path])
        try "one\n".write(to: work.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        repo.stage(["a.txt"])
        repo.commit(message: "First", amend: false)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testPushSetsUpstreamAndClearsAhead() {
        var copy = repo.status()
        XCTAssertNil(copy.upstream)
        XCTAssertEqual(copy.ahead, 0, "nothing to count without an upstream")

        var lines: [String] = []
        let result = repo.push(branch: "main", setUpstream: true, force: false) { line in
            lines.append(line)
        }
        XCTAssertTrue(result.ok, result.err)

        copy = repo.status()
        XCTAssertEqual(copy.upstream, "origin/main")
        XCTAssertEqual(copy.ahead, 0)
        XCTAssertFalse(lines.isEmpty, "git writes progress to stderr — that is what we show")
    }

    func testFetchSeesNewCommitsAndPullBringsThem() throws {
        repo.push(branch: "main", setUpstream: true, force: false)

        // The second clone plays a colleague who pushed before us.
        let other = root.appendingPathComponent("other")
        Shell.run(GitRepo.gitPath, ["clone", origin.path, other.path], timeout: 60)
        let mate = GitRepo(url: other)
        mate.run(["config", "user.name", "Zoë"])
        mate.run(["config", "user.email", "mate@devclean.local"])
        try "two\n".write(to: other.appendingPathComponent("b.txt"), atomically: true, encoding: .utf8)
        mate.stage(["b.txt"])
        mate.commit(message: "Colleague's commit", amend: false)
        XCTAssertTrue(mate.push(branch: "main", setUpstream: false, force: false).ok)

        XCTAssertTrue(repo.fetch().ok)
        XCTAssertEqual(repo.status().behind, 1, "after fetch it is visible that we are behind")

        XCTAssertTrue(repo.pull().ok)
        let copy = repo.status()
        XCTAssertEqual(copy.behind, 0)
        XCTAssertEqual(repo.commits(skip: 0, limit: 1).first?.subject, "Colleague's commit")
    }

    /// Diverged branches: an ordinary push must refuse, not overwrite someone else's work.
    func testPushRejectsNonFastForward() throws {
        repo.push(branch: "main", setUpstream: true, force: false)

        let other = root.appendingPathComponent("other")
        Shell.run(GitRepo.gitPath, ["clone", origin.path, other.path], timeout: 60)
        let mate = GitRepo(url: other)
        mate.run(["config", "user.name", "Zoë"])
        mate.run(["config", "user.email", "mate@devclean.local"])
        try "theirs\n".write(to: other.appendingPathComponent("c.txt"), atomically: true, encoding: .utf8)
        mate.stage(["c.txt"])
        mate.commit(message: "Their commit", amend: false)
        mate.push(branch: "main", setUpstream: false, force: false)

        try "ours\n".write(to: repo.url.appendingPathComponent("d.txt"),
                           atomically: true, encoding: .utf8)
        repo.stage(["d.txt"])
        repo.commit(message: "Our commit", amend: false)

        let result = repo.push(branch: "main", setUpstream: false, force: false)

        XCTAssertFalse(result.ok)
        let hint = GitErrorHint.explain(result.out + result.err)
        XCTAssertNotNil(hint, "the refusal must be explained in words, not raw stderr")
        XCTAssertTrue(hint?.contains("pull") ?? false)
    }

    func testRemoteBranchesAreMarked() {
        repo.push(branch: "main", setUpstream: true, force: false)
        repo.fetch()

        let branches = repo.branches()

        XCTAssertTrue(branches.contains { $0.name == "origin/main" && $0.isRemote })
        XCTAssertEqual(branches.first { $0.name == "origin/main" }?.shortName, "main")
        XCTAssertEqual(branches.first { $0.isCurrent }?.upstream, "origin/main")
    }
}

/// Progress comes from stderr line by line — split both by "\n" and by "\r",
/// which git uses to redraw percentages.
final class ShellStreamTests: XCTestCase {

    func testReportsLinesSplitByReturnAndNewline() {
        var lines: [String] = []
        let result = Shell.run("/bin/sh",
                               ["-c", "printf 'Counting objects: 10%%\\rCounting objects: 100%%\\rDone\\n' 1>&2"],
                               timeout: 20) { line in
            lines.append(line)
        }

        XCTAssertTrue(result.ok)
        XCTAssertEqual(lines, ["Counting objects: 10%", "Counting objects: 100%", "Done"])
        // The full output stays intact meanwhile — it is shown in the log.
        XCTAssertTrue(result.err.contains("Done"))
    }
}
