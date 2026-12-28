import Foundation

/// Actions that turn a diagnosis from the "Git Health" screen into a fix.
/// Everything runs only on the user's explicit command.
enum GitActions {

    // MARK: Environment readiness

    enum GhState: Equatable {
        case notInstalled
        case notAuthenticated(String)
        case ready(account: String)

        var canPublish: Bool { if case .ready = self { return true }; return false }
    }

    static var gitPath: String { ToolLocator.path(for: "git") ?? "/usr/bin/git" }

    static func identityConfigured() -> Bool {
        let name = run(["config", "--get", "user.name"], at: nil).trimmedOut
        let email = run(["config", "--get", "user.email"], at: nil).trimmedOut
        return !name.isEmpty && !email.isEmpty
    }

    static func ghState() -> GhState {
        guard let gh = ToolLocator.path(for: "gh") else { return .notInstalled }
        let result = Shell.run(gh, ["auth", "status"], timeout: 25)
        let text = result.out + result.err
        guard result.ok else {
            return .notAuthenticated(text.isEmpty ? "gh is not signed in" : text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        // "✓ Logged in to github.com account <name> (...)"
        let account = text
            .split(separator: "\n")
            .first { $0.contains("account") }
            .flatMap { line -> String? in
                let parts = line.split(separator: " ")
                guard let index = parts.firstIndex(of: "account"), index + 1 < parts.count else { return nil }
                return String(parts[index + 1])
            }
        return .ready(account: account ?? "github.com")
    }

    // MARK: Accounts

    /// Which servers this Mac is already connected to. We look at GitHub, GitLab and the servers
    /// that host the user's projects. We ask nothing and change nothing:
    /// `gh` says whether the user is signed in, and over SSH the server itself names the key owner.
    static func detectAccounts(remotes: [String], gh: GhState) -> [GitAccount] {
        var hosts: [(host: String, scheme: String)] = [("github.com", "https"), ("gitlab.com", "https")]
        for found in GitHosting.hosts(in: remotes) where !hosts.contains(where: { $0.host == found.host }) {
            hosts.append(found)
        }
        hosts = Array(hosts.prefix(6))

        var result = [GitAccount?](repeating: nil, count: hosts.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: hosts.count) { index in
            let account = probe(host: hosts[index].host, scheme: hosts[index].scheme, gh: gh)
            lock.lock(); result[index] = account; lock.unlock()
        }
        return result.compactMap { $0 }
    }

    private static func probe(host: String, scheme: String, gh: GhState) -> GitAccount {
        if host == "github.com" {
            switch gh {
            case .ready(let account):
                return GitAccount(kind: .github, host: host, owner: account, access: .gh)
            case .notInstalled:
                return GitAccount(kind: .github, host: host, owner: "",
                                  access: .none("Needs the gh tool: brew install gh"))
            case .notAuthenticated:
                return GitAccount(kind: .github, host: host, owner: "", access: .none("Not signed in"))
            }
        }
        let guessed: GitAccount.Kind = host.contains("gitlab") ? .gitlab : .other
        guard GitHosting.isValidHost(host) else {
            return GitAccount(kind: guessed, host: host, owner: "", access: .none("Unrecognized server address"), scheme: scheme)
        }
        // BatchMode: if the key is rejected, ssh fails right away instead of waiting for a password.
        let answer = Shell.run("/usr/bin/ssh",
                               ["-o", "BatchMode=yes", "-o", "ConnectTimeout=6", "-T",
                                "git@\(GitHosting.bareHost(host))"],
                               timeout: 12)
        let text = answer.out + answer.err
        if let greeting = GitHosting.parseGreeting(text) {
            return GitAccount(kind: greeting.kind, host: host, owner: greeting.user, access: .ssh, scheme: scheme)
        }
        let reason = text.contains("Permission denied")
            ? "This Mac's SSH key is not added here"
            : "Server is not responding"
        return GitAccount(kind: guessed, host: host, owner: "", access: .none(reason), scheme: scheme)
    }

    /// This Mac's public key — it is added to the server to connect.
    /// It is not a secret: the private half stays on disk and is not copied anywhere.
    static func publicKey() -> String? {
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh")
        let preferred = ["id_ed25519.pub", "id_ecdsa.pub", "id_rsa.pub"]
        let others = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { $0.hasSuffix(".pub") && !preferred.contains($0) }.sorted()
        for name in preferred + others {
            if let key = try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8),
               key.hasPrefix("ssh-") || key.hasPrefix("ecdsa-") {
                return key.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return nil
    }

    // MARK: Secrets check

    /// Files that must not be published. We look at what will actually go
    /// into the commit — that is, after .gitignore has been applied.
    static func secretsAboutToBeCommitted(in project: DevProject) -> [String] {
        let result = run(["-C", project.url.path, "ls-files", "--cached", "--others", "--exclude-standard"],
                         at: project.url, timeout: 60)
        guard result.ok else { return [] }

        return GitSecrets.suspicious(result.out.split(separator: "\n").map(String.init))
    }

    /// What goes into the commit: `git status` lines like "M  path", "?? path".
    static func changedFiles(in project: DevProject) -> [String] {
        let result = run(["-C", project.url.path, "status", "--porcelain"], at: project.url, timeout: 60)
        guard result.ok else { return [] }
        return result.out.split(separator: "\n").map(String.init)
    }

    // MARK: Operations

    struct ActionResult {
        var success: Bool
        var log: String
        var url: String?
        /// The page where the same thing is done by hand if the automatic way failed.
        var fallback: URL? = nil
        /// The SSH address through which the same push will go through.
        var sshRemote: String? = nil
    }

    /// `git init` + .gitignore + first commit.
    static func initialize(_ project: DevProject, message: String = "Initial commit") -> ActionResult {
        var log = ""

        guard identityConfigured() else {
            return ActionResult(success: false,
                                log: "Git has no name and email set. Run in the terminal:\n" +
                                     "  git config --global user.name \"Your Name\"\n" +
                                     "  git config --global user.email \"you@example.com\"",
                                url: nil)
        }

        if !project.git.isRepo {
            let initResult = run(["-C", project.url.path, "init", "-b", "main"], at: project.url)
            log += initResult.out + initResult.err
            guard initResult.ok else { return ActionResult(success: false, log: log, url: nil) }
        }

        if let created = writeGitignoreIfMissing(project) {
            log += "Created \(created.lastPathComponent)\n"
        }

        let add = run(["-C", project.url.path, "add", "-A"], at: project.url, timeout: 180)
        log += add.out + add.err
        guard add.ok else { return ActionResult(success: false, log: log, url: nil) }

        let commit = run(["-C", project.url.path, "commit", "-m", message], at: project.url, timeout: 180)
        log += commit.out + commit.err
        // "nothing to commit" is not an error, the repository is simply already in order
        let ok = commit.ok || commit.out.contains("nothing to commit")
        return ActionResult(success: ok, log: log, url: nil)
    }

    static func commitAll(_ project: DevProject, message: String, push sendToServer: Bool = false) -> ActionResult {
        guard identityConfigured() else {
            return ActionResult(success: false, log: "Set user.name and user.email in git first.", url: nil)
        }
        var log = ""
        if let created = writeGitignoreIfMissing(project) {
            log += "Created \(created.lastPathComponent)\n"
        }
        let add = run(["-C", project.url.path, "add", "-A"], at: project.url, timeout: 180)
        log += add.out + add.err
        let commit = run(["-C", project.url.path, "commit", "-m", message], at: project.url, timeout: 180)
        log += commit.out + commit.err
        guard commit.ok, sendToServer else { return ActionResult(success: commit.ok, log: log, url: nil) }

        let sent = push(project)
        return ActionResult(success: sent.success, log: log + "\n" + sent.log, url: sent.url)
    }

    static func push(_ project: DevProject) -> ActionResult {
        let branch = project.git.branch ?? "HEAD"
        var result = run(["-C", project.url.path, "push"], at: project.url, timeout: 600, env: noPrompt)
        if !result.ok {
            // upstream is not set — we set it explicitly
            result = run(["-C", project.url.path, "push", "-u", "origin", branch],
                         at: project.url, timeout: 600, env: noPrompt)
        }
        let output = result.out + result.err
        return ActionResult(success: result.ok,
                            log: (result.ok ? "" : (GitErrorHint.explain(output).map { $0 + "\n\n" } ?? "")) + output,
                            url: project.git.remoteURL.flatMap(GitHosting.parse)?.webURL,
                            sshRemote: result.ok ? nil : sshAlternative(remote: project.git.remoteURL, output: output))
    }

    /// https was refused. If this Mac is connected to the same server by SSH key,
    /// returns the repository's SSH address: a push through it goes without a token.
    static func sshAlternative(remote: String?, output: String) -> String? {
        guard let remote, GitErrorHint.isAuthFailure(output),
              let address = GitHosting.parse(remote), let ssh = GitHosting.sshForm(of: remote),
              GitHosting.isValidHost(address.host) else { return nil }
        let answer = Shell.run("/usr/bin/ssh",
                               ["-o", "BatchMode=yes", "-o", "ConnectTimeout=6", "-T",
                                "git@\(GitHosting.bareHost(address.host))"],
                               timeout: 12)
        return GitHosting.parseGreeting(answer.out + answer.err) == nil ? nil : ssh
    }

    /// Change the `origin` address and push the current branch. On failure the previous address is restored,
    /// so that a failed attempt changes nothing in the project.
    static func switchRemoteAndPush(at folder: URL, to address: String,
                                    onErrorLine: (@Sendable (String) -> Void)? = nil) -> ShellResult {
        let path = folder.path
        guard GitHosting.isSafeRemote(address) else {
            return ShellResult(status: 1, out: "", err: "This does not look like a repository address.")
        }
        let previous = run(["-C", path, "remote", "get-url", "origin"], at: folder).trimmedOut
        guard !previous.isEmpty else {
            return ShellResult(status: 1, out: "", err: "The project has no origin address.")
        }
        let changed = run(["-C", path, "remote", "set-url", "origin", address], at: folder)
        guard changed.ok else { return changed }

        let branch = run(["-C", path, "branch", "--show-current"], at: folder).trimmedOut
        let sent = Shell.run(gitPath, ["-C", path, "push", "--progress", "-u", "origin", branch.isEmpty ? "HEAD" : branch],
                             cwd: folder, timeout: 900, env: noPrompt, onErrorLine: onErrorLine)
        if !sent.ok {
            run(["-C", path, "remote", "set-url", "origin", previous], at: folder)
        }
        return sent
    }

    /// Connect the project to an address and push everything there. On GitLab such a push
    /// creates a private project by itself, so a separate "create" is not needed there.
    static func attach(_ project: DevProject, remote: String) -> ActionResult {
        let address = remote.trimmingCharacters(in: .whitespacesAndNewlines)
        guard GitHosting.isSafeRemote(address) else {
            return ActionResult(success: false,
                                log: "This does not look like a repository address. Examples:\n" +
                                     "  git@gitlab.com:name/project.git\n  https://github.com/name/project.git",
                                url: nil)
        }
        var log = ""
        let path = project.url.path

        if !project.git.isRepo || project.git.isEmptyRepo {
            let prepared = initialize(project)
            log += prepared.log
            guard prepared.success else { return ActionResult(success: false, log: log, url: nil) }
        }

        let added = run(["-C", path, "remote", "add", "origin", address], at: project.url)
        log += added.out + added.err
        guard added.ok else { return ActionResult(success: false, log: log, url: nil) }

        let branch = run(["-C", path, "branch", "--show-current"], at: project.url).trimmedOut
        let sent = run(["-C", path, "push", "-u", "origin", branch.isEmpty ? "HEAD" : branch],
                       at: project.url, timeout: 900, env: noPrompt)
        log += sent.out + sent.err
        guard sent.ok else {
            // We do not leave the project connected to an address where nothing was pushed:
            // otherwise it would look published.
            run(["-C", path, "remote", "remove", "origin"], at: project.url)
            return ActionResult(success: false, log: log, url: nil)
        }
        return ActionResult(success: true, log: log, url: GitHosting.parse(address)?.webURL)
    }

    /// Publish the project to the chosen account.
    static func publish(_ project: DevProject, to account: GitAccount, name: String, isPrivate: Bool) -> ActionResult {
        let clean = GitHosting.repoName(from: name)
        guard !clean.isEmpty else {
            return ActionResult(success: false, log: "The repository name must use Latin letters.", url: nil)
        }
        switch account.access {
        case .gh:
            return publishToGitHub(project, name: clean, isPrivate: isPrivate)
        case .ssh:
            var result = attach(project, remote: account.remote(for: clean))
            if !result.success { result.fallback = account.newProjectPage(name: clean) }
            return result
        case .none(let reason):
            return ActionResult(success: false, log: "\(account.title) is not connected: \(reason)", url: nil,
                                fallback: account.bindPage)
        }
    }

    /// Create a repository on GitHub and push. Always through explicit confirmation in the UI.
    static func publishToGitHub(_ project: DevProject, name: String, isPrivate: Bool) -> ActionResult {
        guard let gh = ToolLocator.path(for: "gh") else {
            return ActionResult(success: false,
                                log: "gh not found. Install it: brew install gh, then gh auth login",
                                url: nil)
        }
        var log = ""

        if !project.git.isRepo || project.git.isEmptyRepo {
            let prepared = initialize(project)
            log += prepared.log
            guard prepared.success else { return ActionResult(success: false, log: log, url: nil) }
        }

        var arguments = ["repo", "create", name,
                         "--source", project.url.path,
                         "--remote", "origin",
                         "--push"]
        arguments.append(isPrivate ? "--private" : "--public")

        let result = Shell.run(gh, arguments, cwd: project.url, timeout: 900)
        log += result.out + result.err

        let url = (result.out + result.err)
            .split(separator: "\n")
            .map(String.init)
            .first { $0.contains("github.com") }?
            .trimmingCharacters(in: .whitespaces)

        return ActionResult(success: result.ok, log: log, url: url)
    }

    // MARK: Helpers

    @discardableResult
    private static func writeGitignoreIfMissing(_ project: DevProject) -> URL? {
        let url = project.url.appendingPathComponent(".gitignore")
        guard !FileManager.default.fileExists(atPath: url.path) else { return nil }
        let rootFiles = (try? FileManager.default.contentsOfDirectory(atPath: project.url.path)) ?? []
        let content = GitignoreTemplates.content(for: project.ecosystems, rootFiles: rootFiles)
        try? content.write(to: url, atomically: true, encoding: .utf8)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// Git must not wait for a password in a terminal that does not exist: let it say right away that there is no access.
    private static let noPrompt = ["GIT_TERMINAL_PROMPT": "0"]

    @discardableResult
    private static func run(_ arguments: [String], at url: URL?, timeout: TimeInterval = 60,
                            env: [String: String]? = nil) -> ShellResult {
        Shell.run(gitPath, arguments, cwd: url, timeout: timeout, env: env)
    }
}
