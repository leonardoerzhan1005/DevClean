import Foundation

/// One repository and all the commands that apply to it.
///
/// A thin layer over `git`: no state other than the path. State lives
/// in `RepoModel`; here it is only "run and parse the output".
struct GitRepo {

    let url: URL

    static var gitPath: String { ToolLocator.path(for: "git") ?? "/usr/bin/git" }

    /// An environment in which git is not allowed to ask anything.
    ///
    /// Without it, a push over HTTPS without saved credentials hangs on the login
    /// prompt until the timeout, and the user sees an endless spinner.
    /// `LC_ALL=C` makes error messages parse the same way
    /// regardless of the system language.
    static let quietEnvironment: [String: String] = [
        "GIT_TERMINAL_PROMPT": "0",
        "GIT_ASKPASS": "/usr/bin/true",
        "SSH_ASKPASS": "/usr/bin/true",
        "SSH_ASKPASS_REQUIRE": "never",
        "GIT_SSH_COMMAND": "ssh -o BatchMode=yes",
        "GIT_PAGER": "cat",
        "LC_ALL": "C"
    ]

    @discardableResult
    func run(_ arguments: [String],
             timeout: TimeInterval = 60,
             input: Data? = nil,
             progress: (@Sendable (String) -> Void)? = nil) -> ShellResult {
        Shell.run(GitRepo.gitPath, ["-C", url.path] + arguments,
                  cwd: url, timeout: timeout,
                  env: GitRepo.quietEnvironment, input: input,
                  onErrorLine: progress)
    }

    // MARK: - Reading

    /// The working copy state in one call: branch, upstream, ahead/behind
    /// and the file lists for the index and the working copy.
    func status() -> GitWorkingCopy {
        let result = run(["-c", "core.quotePath=false",
                          "--no-optional-locks",
                          "status", "--porcelain=v2", "--branch", "-z",
                          "--untracked-files=all"], timeout: 120)
        guard result.ok else { return GitWorkingCopy() }
        var copy = GitStatusParser.parse(result.out)
        copy.operationInProgress = operationInProgress()
        return copy
    }

    /// An unfinished merge/rebase shows up as service files in .git.
    func operationInProgress() -> GitOperation? {
        guard let gitDir = gitDirectory() else { return nil }
        let fm = FileManager.default
        func exists(_ name: String) -> Bool {
            fm.fileExists(atPath: gitDir.appendingPathComponent(name).path)
        }
        if exists("rebase-merge") || exists("rebase-apply") { return .rebase }
        if exists("MERGE_HEAD") { return .merge }
        if exists("CHERRY_PICK_HEAD") { return .cherryPick }
        if exists("REVERT_HEAD") { return .revert }
        if exists("BISECT_LOG") { return .bisect }
        return nil
    }

    func gitDirectory() -> URL? {
        let result = run(["rev-parse", "--absolute-git-dir"], timeout: 20)
        guard result.ok else { return nil }
        let path = result.trimmedOut
        return path.isEmpty ? nil : URL(fileURLWithPath: path)
    }

    func isRepository() -> Bool {
        run(["rev-parse", "--is-inside-work-tree"], timeout: 20).trimmedOut == "true"
    }

    /// The diff of one file. `stage: .index` is what is already staged for the commit,
    /// `.worktree` is what is not yet.
    func diff(path: String, stage: GitStage, untracked: Bool = false,
              context: Int = 3) -> GitFileDiff? {
        var arguments = ["-c", "core.quotePath=false", "diff",
                         "--no-color", "--no-ext-diff", "-U\(context)"]

        if untracked && stage == .worktree {
            // A new file is not known to git yet — compare it with nothing.
            // `--no-index` returns 1 when there are differences: that is not an error.
            arguments += ["--no-index", "--", "/dev/null", path]
        } else {
            if stage == .index { arguments.append("--cached") }
            arguments += ["--", path]
        }

        let result = run(arguments, timeout: 120)
        guard result.ok || result.status == 1 else { return nil }
        return GitDiffParser.parse(result.out, fallbackPath: path).first
    }

    /// The last commit's message — for amending (`amend`).
    func lastCommitMessage() -> String? {
        let result = run(["log", "-1", "--format=%B"], timeout: 20)
        guard result.ok else { return nil }
        return result.out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Index

    @discardableResult
    func stage(_ paths: [String]) -> ShellResult {
        run(["add", "--"] + paths, timeout: 300)
    }

    /// Unstage. In a repository with no commits `restore --staged`
    /// has nothing to compare with — only `rm --cached` works there.
    @discardableResult
    func unstage(_ paths: [String], hasCommits: Bool) -> ShellResult {
        if hasCommits {
            return run(["restore", "--staged", "--"] + paths, timeout: 300)
        }
        return run(["rm", "--cached", "-r", "--quiet", "--"] + paths, timeout: 300)
    }

    /// Mark a new file as "intent to add": without it `git diff`
    /// doesn't see it, so a single hunk can't be staged.
    @discardableResult
    func intentToAdd(_ paths: [String]) -> ShellResult {
        run(["add", "--intent-to-add", "--"] + paths, timeout: 120)
    }

    /// Apply a patch to the index. `reverse` unstages the hunk.
    func applyToIndex(patch: String, reverse: Bool) -> ShellResult {
        var arguments = ["apply", "--cached", "--whitespace=nowarn"]
        if reverse { arguments.append("--reverse") }
        arguments.append("-")
        return run(arguments, timeout: 120, input: Data(patch.utf8))
    }

    /// Apply a patch to the working copy — this is how a single hunk of changes is discarded.
    func applyToWorktree(patch: String, reverse: Bool) -> ShellResult {
        var arguments = ["apply", "--whitespace=nowarn"]
        if reverse { arguments.append("--reverse") }
        arguments.append("-")
        return run(arguments, timeout: 120, input: Data(patch.utf8))
    }

    // MARK: - Discarding changes

    /// Changes are discarded through stash, not through `checkout --`.
    ///
    /// In DevClean everything that gets deleted can be brought back: cleanup goes to the Trash,
    /// and changes go to the stash. `git stash pop` brings them back in full.
    func stashAway(_ paths: [String], message: String) -> ShellResult {
        run(["stash", "push", "--include-untracked", "--message", message, "--"] + paths,
            timeout: 300)
    }

    // MARK: - Commit

    /// The message goes in a file, not `-m`: multi-line text with empty
    /// lines and quotes doesn't survive command-line arguments
    /// without loss, while `-F` passes it verbatim.
    func commit(message: String, amend: Bool) -> ShellResult {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("devclean-commit-\(UUID().uuidString).txt")
        guard (try? message.write(to: file, atomically: true, encoding: .utf8)) != nil else {
            return ShellResult(status: -1, out: "", err: "Couldn't write the commit message to a temporary file.")
        }
        defer { try? FileManager.default.removeItem(at: file) }

        var arguments = ["commit", "--file", file.path, "--cleanup=strip"]
        if amend { arguments.append("--amend") }
        return run(arguments, timeout: 600)
    }

    // MARK: - History

    /// Commits of the current branch, in batches. Ordered by date: that way the graph reads
    /// as a history rather than a tree traversal.
    func commits(skip: Int, limit: Int) -> [GitCommit] {
        let result = run(["-c", "core.quotePath=false", "--no-optional-locks",
                          "log", "-z", "--date-order",
                          "--pretty=format:\(GitLog.format)",
                          "--skip=\(skip)", "--max-count=\(limit)"], timeout: 180)
        guard result.ok else { return [] }
        return GitLog.parse(result.out, remotes: remotes())
    }

    /// Remote names — they tell the ref `origin/main` apart from the local
    /// branch `feature/login`: a single slash doesn't say which it is.
    func remotes() -> [String] {
        run(["remote"], timeout: 20).out.split(separator: "\n").map(String.init)
    }

    /// The files of a commit. For a merge we show the difference with the first parent —
    /// what this commit brought into the branch it landed on.
    func files(of commit: GitCommit) -> [GitCommitFile] {
        var arguments = ["-c", "core.quotePath=false", "diff-tree",
                         "--no-commit-id", "-r", "-M", "--name-status", "-z", "--root"]
        if let base = commit.base {
            arguments += [base, commit.oid]
        } else {
            arguments.append(commit.oid)
        }
        let result = run(arguments, timeout: 120)
        guard result.ok else { return [] }
        return GitLog.parseNameStatus(result.out)
    }

    /// The diff of one file within a commit.
    func diff(of commit: GitCommit, path: String, context: Int = 3) -> GitFileDiff? {
        var arguments = ["-c", "core.quotePath=false", "diff",
                         "--no-color", "--no-ext-diff", "-M", "-U\(context)"]
        if let base = commit.base {
            arguments += [base, commit.oid]
        } else {
            // A root commit has nothing to compare with — use the empty tree.
            arguments += [Self.emptyTree, commit.oid]
        }
        arguments += ["--", path]

        let result = run(arguments, timeout: 180)
        guard result.ok || result.status == 1 else { return nil }
        return GitDiffParser.parse(result.out, fallbackPath: path).first
    }

    /// The hash of the empty tree — the first commit is compared with it.
    static let emptyTree = "4b825dc642cb6eb9a060e54bf8d69288fbee4904"

    // MARK: - Branches and stash

    func branches() -> [GitBranch] {
        let format = ["%(refname:short)", "%(upstream:short)", "%(HEAD)",
                      "%(committerdate:unix)", "%(contents:subject)"]
            .joined(separator: GitLog.separator)

        let result = run(["for-each-ref", "--format=\(format)",
                          "refs/heads", "refs/remotes"], timeout: 60)
        guard result.ok else { return [] }

        // A remote branch name starts with the remote's name — there is no other sign:
        // the local branch "feature/login" contains a slash too.
        let remotes = remotes()

        return result.out.split(separator: "\n").compactMap { line in
            let fields = line.components(separatedBy: GitLog.separator)
            guard fields.count >= 5, !fields[0].isEmpty else { return nil }
            let name = fields[0]
            // origin/HEAD is a pointer to the default branch, not a branch.
            guard !name.hasSuffix("/HEAD") else { return nil }

            var branch = GitBranch(name: name,
                                   isRemote: remotes.contains { name.hasPrefix($0 + "/") },
                                   isCurrent: fields[2] == "*",
                                   upstream: fields[1].isEmpty ? nil : fields[1],
                                   subject: fields[4])
            if let stamp = TimeInterval(fields[3]) {
                branch.lastCommit = Date(timeIntervalSince1970: stamp)
            }
            // for-each-ref gives the ahead/behind counters only as text
            // that depends on the language. Count them ourselves — and only for the current
            // branch: the others aren't worth a call each.
            if branch.isCurrent, let upstream = branch.upstream {
                let counts = aheadBehind(local: name, upstream: upstream)
                branch.ahead = counts.ahead
                branch.behind = counts.behind
            }
            return branch
        }
    }

    func aheadBehind(local: String, upstream: String) -> (ahead: Int, behind: Int) {
        let result = run(["rev-list", "--left-right", "--count", "\(upstream)...\(local)"],
                         timeout: 60)
        let parts = result.trimmedOut.split(separator: "\t")
        guard parts.count == 2 else { return (0, 0) }
        return (Int(parts[1]) ?? 0, Int(parts[0]) ?? 0)
    }

    func checkout(_ branch: GitBranch) -> ShellResult {
        if branch.isRemote {
            // A remote branch is checked out as a local one with the same name
            // and upstream configured — that is how it is done by hand and what people expect.
            let local = branch.shortName
            let existing = run(["rev-parse", "--verify", "--quiet", local], timeout: 20)
            if existing.ok {
                return run(["checkout", local], timeout: 300)
            }
            return run(["checkout", "-b", local, "--track", branch.name], timeout: 300)
        }
        return run(["checkout", branch.name], timeout: 300)
    }

    func createBranch(_ name: String, checkout: Bool) -> ShellResult {
        run(checkout ? ["checkout", "-b", name] : ["branch", name], timeout: 120)
    }

    func deleteBranch(_ branch: GitBranch, force: Bool) -> ShellResult {
        run(["branch", force ? "-D" : "-d", branch.name], timeout: 120)
    }

    func stashes() -> [GitStashEntry] {
        let format = ["%gd", "%gs", "%at"].joined(separator: GitLog.separator)
        let result = run(["stash", "list", "--format=\(format)"], timeout: 60)
        guard result.ok else { return [] }

        return result.out.split(separator: "\n").enumerated().compactMap { index, line in
            let fields = line.components(separatedBy: GitLog.separator)
            guard !fields.isEmpty else { return nil }
            var entry = GitStashEntry(index: index,
                                      message: fields.count > 1 ? fields[1] : String(fields[0]))
            if fields.count > 2, let stamp = TimeInterval(fields[2]) {
                entry.date = Date(timeIntervalSince1970: stamp)
            }
            return entry
        }
    }

    func popStash(_ entry: GitStashEntry) -> ShellResult {
        run(["stash", "pop", entry.name], timeout: 300)
    }

    func dropStash(_ entry: GitStashEntry) -> ShellResult {
        run(["stash", "drop", entry.name], timeout: 120)
    }

    // MARK: - Network

    func push(branch: String?, setUpstream: Bool, force: Bool,
              progress: (@Sendable (String) -> Void)? = nil) -> ShellResult {
        var arguments = ["push", "--progress"]
        if force { arguments.append("--force-with-lease") }
        if setUpstream, let branch {
            arguments += ["--set-upstream", "origin", branch]
        }
        return run(arguments, timeout: 900, progress: progress)
    }

    /// The `origin` address, or an empty string if there is no server.
    func originURL() -> String {
        run(["remote", "get-url", "origin"], timeout: 20).trimmedOut
    }

    func fetch(progress: (@Sendable (String) -> Void)? = nil) -> ShellResult {
        run(["fetch", "--prune", "--progress"], timeout: 600, progress: progress)
    }

    /// `--ff-only` only: a plain pull silently creates a merge commit or
    /// drifts into a rebase, and a screen without history has no way to sort that out.
    func pull(progress: (@Sendable (String) -> Void)? = nil) -> ShellResult {
        run(["pull", "--ff-only", "--progress"], timeout: 900, progress: progress)
    }
}
