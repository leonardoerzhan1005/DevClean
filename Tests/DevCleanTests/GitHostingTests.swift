import XCTest
@testable import DevClean

/// Parsing addresses and server replies and choosing an account — without the network.
final class GitHostingTests: XCTestCase {

    func testParsesTheUsualAddressShapes() {
        XCTAssertEqual(GitHosting.parse("git@gitlab.com:anna/notes.git"),
                       RemoteAddress(host: "gitlab.com", owner: "anna", name: "notes", isSSH: true))
        XCTAssertEqual(GitHosting.parse("https://github.com/Anna/Notes"),
                       RemoteAddress(host: "github.com", owner: "Anna", name: "Notes", isSSH: false))
        XCTAssertEqual(GitHosting.parse("https://token@gitlab.com/team/mobile/app.git"),
                       RemoteAddress(host: "gitlab.com", owner: "team/mobile", name: "app", isSSH: false))
        XCTAssertEqual(GitHosting.parse("ssh://git@git.example.org:2222/anna/notes.git"),
                       RemoteAddress(host: "git.example.org", owner: "anna", name: "notes", isSSH: true))
        XCTAssertEqual(GitHosting.parse("http://10.0.0.5:8080/anna/notes.git"),
                       RemoteAddress(host: "10.0.0.5:8080", owner: "anna", name: "notes", isSSH: false, scheme: "http"))
    }

    func testWebPageOfARepository() {
        XCTAssertEqual(GitHosting.parse("git@gitlab.com:anna/notes.git")?.webURL, "https://gitlab.com/anna/notes")
        XCTAssertEqual(GitHosting.parse("http://10.0.0.5:8080/anna/notes.git")?.webURL, "http://10.0.0.5:8080/anna/notes")
    }

    func testRefusesWhatIsNotAServerAddress() {
        for bad in ["", "/Users/anna/repo.git", "notes", "https://github.com/onlyowner",
                    "ext::sh -c 'rm -rf ~'", "ext::foo/bar", "-oProxyCommand=evil:a/b",
                    "--upload-pack=evil", "git@-evil.com:a/b", "file:///tmp/a/b",
                    "git@gitlab.com:anna/../notes", "git@gitlab.com:anna/my notes"] {
            XCTAssertNil(GitHosting.parse(bad), bad)
        }
    }

    func testSafeRemoteAllowsServersAndLocalFolders() {
        XCTAssertTrue(GitHosting.isSafeRemote("git@gitlab.com:anna/notes.git"))
        XCTAssertTrue(GitHosting.isSafeRemote("/Volumes/Backup/notes.git"))
        XCTAssertFalse(GitHosting.isSafeRemote("--upload-pack=evil"))
        XCTAssertFalse(GitHosting.isSafeRemote("ext::sh -c evil"))
        XCTAssertFalse(GitHosting.isSafeRemote("notes"))
    }

    func testHostsAreOrderedByHowOftenTheyAreUsed() {
        let hosts = GitHosting.hosts(in: [
            "git@gitlab.com:anna/a.git", "https://gitlab.com/anna/b.git", "https://github.com/anna/c",
            "http://10.0.0.5/anna/d.git", "git@10.0.0.5:anna/e.git", "git@gitlab.com:anna/f.git", "/local/path"
        ])
        XCTAssertEqual(hosts.map(\.host), ["gitlab.com", "10.0.0.5", "github.com"])
        XCTAssertEqual(hosts.map(\.scheme), ["https", "http", "https"])
    }

    func testServerGreetingTellsWhoseKeyItIs() {
        let gitlab = GitHosting.parseGreeting("Welcome to GitLab, @anna.dev!\n")
        XCTAssertEqual(gitlab?.kind, .gitlab)
        XCTAssertEqual(gitlab?.user, "anna.dev")

        let github = GitHosting.parseGreeting("Hi anna! You've successfully authenticated, but GitHub does not provide shell access.")
        XCTAssertEqual(github?.kind, .github)
        XCTAssertEqual(github?.user, "anna")

        let gitea = GitHosting.parseGreeting("Hi there, anna! You've successfully authenticated with the key named mac, but Gitea does not provide shell access.")
        XCTAssertEqual(gitea?.kind, .other)
        XCTAssertEqual(gitea?.user, "anna")

        XCTAssertNil(GitHosting.parseGreeting("git@gitlab.com: Permission denied (publickey)."))
        XCTAssertNil(GitHosting.parseGreeting("ssh: connect to host 10.0.0.5 port 22: Operation timed out"))
    }

    func testFindsTheOneTimeCodeInGhOutput() {
        XCTAssertEqual(GitHosting.deviceCode(in: "! One-time code (AB12-CD34) copied to clipboard\nOpen this URL…"), "AB12-CD34")
        XCTAssertEqual(GitHosting.deviceCode(in: "! First copy your one-time code: 9F3A-00ZZ"), "9F3A-00ZZ")
        XCTAssertNil(GitHosting.deviceCode(in: "Open this URL to continue in your web browser"))
    }

    func testRepositoryNameIsMadeSafe() {
        XCTAssertEqual(GitHosting.repoName(from: "  My  Cool App "), "My-Cool-App")
        XCTAssertEqual(GitHosting.repoName(from: "notes.git"), "notes")
        XCTAssertEqual(GitHosting.repoName(from: "weather_app-2.0"), "weather_app-2.0")
        XCTAssertEqual(GitHosting.repoName(from: "日本語"), "")
        XCTAssertEqual(GitHosting.repoName(from: "--force"), "force")
        XCTAssertEqual(GitHosting.repoName(from: "a/b;rm"), "abrm")
    }

    func testAccountKnowsItsAddressesAndPages() {
        let gitlab = GitAccount(kind: .gitlab, host: "gitlab.com", owner: "anna", access: .ssh)
        XCTAssertEqual(gitlab.remote(for: "notes"), "git@gitlab.com:anna/notes.git")
        XCTAssertEqual(gitlab.title, "GitLab")
        XCTAssertTrue(gitlab.canCreate)
        XCTAssertEqual(gitlab.bindPage?.absoluteString, "https://gitlab.com/-/user_settings/ssh_keys")
        XCTAssertEqual(gitlab.newProjectPage(name: "notes")?.absoluteString, "https://gitlab.com/projects/new")

        let home = GitAccount(kind: .gitlab, host: "10.0.0.5:8080", owner: "anna", access: .ssh, scheme: "http")
        XCTAssertEqual(home.remote(for: "notes"), "git@10.0.0.5:anna/notes.git")
        XCTAssertEqual(home.title, "GitLab · 10.0.0.5:8080")
        XCTAssertEqual(home.bindPage?.absoluteString, "http://10.0.0.5:8080/-/profile/keys")

        let github = GitAccount(kind: .github, host: "github.com", owner: "anna", access: .gh)
        XCTAssertEqual(github.remote(for: "notes"), "https://github.com/anna/notes.git")
        XCTAssertEqual(github.newProjectPage(name: "my notes")?.absoluteString,
                       "https://github.com/new?name=my%20notes&visibility=private")

        // GitHub will not create a repository with an SSH key alone, and neither will a third-party server.
        XCTAssertFalse(GitAccount(kind: .github, host: "github.com", owner: "anna", access: .ssh).canCreate)
        XCTAssertFalse(GitAccount(kind: .other, host: "git.example.org", owner: "anna", access: .ssh).canCreate)
        let unbound = GitAccount(kind: .gitlab, host: "gitlab.com", owner: "", access: .none("Server is not responding"))
        XCTAssertFalse(unbound.isConnected)
        XCTAssertFalse(unbound.canCreate)
        XCTAssertEqual(unbound.note, "Server is not responding")
    }

    func testServerKindIsReadFromTheAddress() {
        XCTAssertEqual(GitHosting.kind(ofHost: "github.com"), .github)
        XCTAssertEqual(GitHosting.kind(ofHost: "GitLab.com"), .gitlab)
        XCTAssertEqual(GitHosting.kind(ofHost: "gitlab.company.org:8443"), .gitlab)
        XCTAssertEqual(GitHosting.kind(ofHost: "10.0.0.5"), .other, "A home server cannot be recognized by its address")

        // …until it has answered that it is GitLab.
        let home = GitAccount(kind: .gitlab, host: "10.0.0.5", owner: "anna", access: .ssh)
        XCTAssertEqual(GitHosting.kind(ofHost: "10.0.0.5", accounts: [home]), .gitlab)
        let silent = GitAccount(kind: .gitlab, host: "10.0.0.5", owner: "", access: .none("Server is not responding"))
        XCTAssertEqual(GitHosting.kind(ofHost: "10.0.0.5", accounts: [silent]), .other)
    }

    func testEveryStackHasItsLogo() {
        for ecosystem in Ecosystem.allCases where ecosystem != .other {
            XCTAssertNotNil(StackIcons.image(for: ecosystem), ecosystem.title)
        }
        XCTAssertNil(StackIcons.image(for: .other))
        XCTAssertEqual(StackIcons.image(for: .unreal)?.isTemplate, true, "The black mark is tinted with the text color")
        XCTAssertEqual(StackIcons.image(for: .flutter)?.isTemplate, false, "The colored mark keeps its own color")
    }

    func testGameEnginesAreRecognizedAndComeFirst() {
        // Unreal itself puts .sln and .xcworkspace alongside — that is not the project's stack.
        let unreal = ProjectMarkers.inspect(contents: ["Game.sln", "Game.xcworkspace", "Game.uproject", "Source", "Content"])
        XCTAssertEqual(unreal.ecosystems, [.unreal])
        XCTAssertTrue(unreal.markers.contains(".uproject"))

        let unity = ProjectMarkers.inspect(contents: ["Assembly-CSharp.csproj", "Game.sln", "ProjectSettings", "Assets"])
        XCTAssertEqual(unity.ecosystems, [.unity])

        XCTAssertEqual(ProjectMarkers.inspect(contents: ["project.godot", "icon.svg"]).ecosystems, [.godot])
        XCTAssertEqual(ProjectMarkers.inspect(contents: ["package.json", "pubspec.yaml"]).ecosystems, [.flutter, .node])

        // Ordinary projects are not affected.
        XCTAssertEqual(ProjectMarkers.inspect(contents: ["App.sln", "App.csproj"]).ecosystems, [.dotnet])
        XCTAssertEqual(ProjectMarkers.inspect(contents: ["App.xcodeproj", "Podfile"]).ecosystems, [.xcode])
    }

    func testBrandMarksAreDrawnOnlyForKnownServers() {
        XCTAssertNotNil(BrandMarks.image(for: .github))
        XCTAssertNotNil(BrandMarks.image(for: .gitlab))
        XCTAssertNil(BrandMarks.image(for: .other))
        XCTAssertEqual(BrandMarks.image(for: .gitlab)?.isTemplate, true)
    }

    func testHttpsAddressHasAnSSHTwin() {
        XCTAssertEqual(GitHosting.sshForm(of: "https://gitlab.com/anna/notes.git"), "git@gitlab.com:anna/notes.git")
        XCTAssertEqual(GitHosting.sshForm(of: "http://10.0.0.5:8080/team/mobile/app"), "git@10.0.0.5:team/mobile/app.git")
        XCTAssertNil(GitHosting.sshForm(of: "git@gitlab.com:anna/notes.git"), "The address is already SSH")
        XCTAssertNil(GitHosting.sshForm(of: "/Volumes/Backup/notes.git"))
    }

    func testLoginRefusalsAreToldApartFromOtherFailures() {
        let gitlab = """
        remote: HTTP Basic: Access denied. If a password was provided for Git authentication, the password was incorrect
        fatal: Authentication failed for 'https://gitlab.com/anna/notes.git/'
        """
        XCTAssertTrue(GitErrorHint.isAuthFailure(gitlab))
        XCTAssertTrue(GitErrorHint.isAuthFailure("fatal: could not read Username for 'https://gitlab.com': terminal prompts disabled"))
        XCTAssertFalse(GitErrorHint.isAuthFailure("! [rejected] main -> main (non-fast-forward)"))
        XCTAssertFalse(GitErrorHint.isAuthFailure("fatal: 'origin' does not appear to be a git repository"))

        XCTAssertEqual(GitErrorHint.explain(gitlab)?.contains("GitHub"), false, "GitHub is mentioned only when the server is GitHub")
        XCTAssertNil(GitActions.sshAlternative(remote: "git@gitlab.com:anna/notes.git", output: gitlab), "Already SSH — nothing to offer")
        XCTAssertNil(GitActions.sshAlternative(remote: "https://gitlab.com/anna/notes.git", output: "non-fast-forward"))
    }

    func testPrefersTheAccountThatAlreadyHoldsMostProjects() {
        let github = GitAccount(kind: .github, host: "github.com", owner: "anna", access: .gh)
        let gitlab = GitAccount(kind: .gitlab, host: "gitlab.com", owner: "Anna", access: .ssh)
        let unbound = GitAccount(kind: .gitlab, host: "10.0.0.5", owner: "", access: .none("Server is not responding"))
        let remotes = ["git@gitlab.com:anna/a.git", "https://gitlab.com/anna/sub/b.git",
                       "https://github.com/anna/c", "https://github.com/someone-else/d",
                       "https://github.com/someone-else/e", "git@10.0.0.5:anna/f.git"]

        XCTAssertEqual(GitHosting.projectCount(of: gitlab, in: remotes), 2)
        XCTAssertEqual(GitHosting.projectCount(of: github, in: remotes), 1, "Other people's repositories do not count")
        XCTAssertEqual(GitHosting.preferred([github, gitlab, unbound], remotes: remotes)?.host, "gitlab.com")
        XCTAssertEqual(GitHosting.preferred([github, gitlab], remotes: [])?.host, "github.com", "On a tie, the first one")
        XCTAssertNil(GitHosting.preferred([unbound], remotes: remotes))
    }
}

/// Connecting and pushing with real git: an empty repository in a neighboring folder stands in for the server.
final class GitPublishTests: XCTestCase {

    private var root: URL!
    private var work: URL!
    private var server: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("devclean-publish-\(UUID().uuidString)")
        work = root.appendingPathComponent("notes")
        server = root.appendingPathComponent("server.git")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        Shell.run("/usr/bin/git", ["init", "--bare", "-b", "main", server.path], timeout: 30)
        git(["init", "-b", "main"])
        git(["config", "user.email", "tests@devclean.local"])
        git(["config", "user.name", "Tests"])
        try "hello".write(to: work.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        git(["add", "-A"])
        git(["commit", "-m", "first"])
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    @discardableResult
    private func git(_ arguments: [String], at url: URL? = nil) -> String {
        Shell.run("/usr/bin/git", ["-C", (url ?? work).path] + arguments, timeout: 30).trimmedOut
    }

    private var project: DevProject {
        var project = DevProject(url: work, name: "notes")
        project.git = GitInspector.inspect(work)
        return project
    }

    func testAttachBindsTheAddressAndSendsEverything() {
        let result = GitActions.attach(project, remote: server.path)

        XCTAssertTrue(result.success, result.log)
        XCTAssertEqual(git(["remote", "get-url", "origin"]), server.path)
        XCTAssertEqual(git(["rev-parse", "main"], at: server), git(["rev-parse", "HEAD"]))
        let info = GitInspector.inspect(work)
        XCTAssertTrue(info.hasRemote)
        XCTAssertEqual(info.ahead, 0, "After pushing, the local branch is not ahead of the server")
    }

    func testFailedSendLeavesTheProjectUnbound() {
        let result = GitActions.attach(project, remote: root.appendingPathComponent("missing.git").path)

        XCTAssertFalse(result.success)
        XCTAssertEqual(git(["remote"]), "", "The project must not look published")
    }

    func testUnsafeAddressIsRefusedBeforeGitIsTouched() {
        let result = GitActions.attach(project, remote: "--upload-pack=touch /tmp/pwned")

        XCTAssertFalse(result.success)
        XCTAssertEqual(git(["remote"]), "")
    }

    func testCommitCanAlsoSendToTheServer() throws {
        try XCTSkipUnless(GitActions.identityConfigured(), "Name and email are not set in git on this machine")
        XCTAssertTrue(GitActions.attach(project, remote: server.path).success)
        try "changed".write(to: work.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        try "new".write(to: work.appendingPathComponent("b.txt"), atomically: true, encoding: .utf8)

        XCTAssertEqual(GitActions.changedFiles(in: project).sorted(), [" M a.txt", "?? b.txt"])

        let local = GitActions.commitAll(project, message: "second")
        XCTAssertTrue(local.success, local.log)
        XCTAssertEqual(git(["rev-list", "--count", "main"], at: server), "1", "Without the checkbox nothing goes to the server")

        try "again".write(to: work.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        let sent = GitActions.commitAll(project, message: "third", push: true)
        XCTAssertTrue(sent.success, sent.log)
        XCTAssertEqual(git(["rev-list", "--count", "main"], at: server), "3")
        XCTAssertEqual(GitInspector.inspect(work).dirtyFiles, 0)
    }

    /// An Unreal game without a repository: the first commit must not drag in rebuildable files.
    func testFirstCommitOfAnUnrealProjectSkipsRebuildableFolders() throws {
        try XCTSkipUnless(GitActions.identityConfigured(), "Name and email are not set in git on this machine")
        let game = root.appendingPathComponent("game")
        for (path, text) in [("Game.uproject", "{}"), ("Source/Game.cpp", "int main(){}"),
                             ("Content/Hero.uasset", "asset"), ("Intermediate/Build/x.obj", "obj"),
                             ("DerivedDataCache/a.udd", "cache"), ("Saved/Logs/game.log", "log"),
                             ("Binaries/Mac/Game", "bin"), (".env", "KEY=1")] {
            let url = game.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        }
        var project = DevProject(url: game, name: "game")
        project.git = GitInspector.inspect(game)

        let result = GitActions.initialize(project)

        XCTAssertTrue(result.success, result.log)
        let committed = git(["ls-files"], at: game).split(separator: "\n").map(String.init).sorted()
        XCTAssertEqual(committed, [".gitignore", "Content/Hero.uasset", "Game.uproject", "Source/Game.cpp"])
    }

    func testExistingGitignoreIsLeftAlone() throws {
        try XCTSkipUnless(GitActions.identityConfigured(), "Name and email are not set in git on this machine")
        let mine = "# à moi\nsecret.txt\n"
        try mine.write(to: work.appendingPathComponent(".gitignore"), atomically: true, encoding: .utf8)
        try "x".write(to: work.appendingPathComponent("b.txt"), atomically: true, encoding: .utf8)

        XCTAssertTrue(GitActions.commitAll(project, message: "second").success)
        XCTAssertEqual(try String(contentsOf: work.appendingPathComponent(".gitignore"), encoding: .utf8), mine)
    }

    func testTemplatesAddEngineBlocksByProjectFile() {
        let plain = GitignoreTemplates.content(for: [.node])
        XCTAssertTrue(plain.contains("node_modules/"))
        XCTAssertTrue(plain.contains(".env"))
        XCTAssertFalse(plain.contains("DerivedDataCache"))

        let unreal = GitignoreTemplates.content(for: [], rootFiles: ["Game.uproject", "Content"])
        XCTAssertTrue(unreal.contains("/Intermediate/"))
        XCTAssertTrue(unreal.contains("/DerivedDataCache/"))
        XCTAssertTrue(GitignoreTemplates.content(for: [.xcode]).contains("\nbuild/"))
        XCTAssertTrue(GitignoreTemplates.content(for: [.unity]).contains("/UserSettings/"))
    }

    func testSwitchingAddressSendsAndKeepsTheNewAddress() {
        XCTAssertTrue(GitActions.attach(project, remote: root.appendingPathComponent("old.git").path).success == false)
        git(["remote", "add", "origin", root.appendingPathComponent("old.git").path])

        let sent = GitActions.switchRemoteAndPush(at: work, to: server.path)

        XCTAssertTrue(sent.ok, sent.err)
        XCTAssertEqual(git(["remote", "get-url", "origin"]), server.path)
        XCTAssertEqual(git(["rev-parse", "main"], at: server), git(["rev-parse", "HEAD"]))
    }

    func testFailedSwitchPutsTheOldAddressBack() {
        git(["remote", "add", "origin", server.path])
        let missing = root.appendingPathComponent("missing.git").path

        XCTAssertFalse(GitActions.switchRemoteAndPush(at: work, to: missing).ok)
        XCTAssertEqual(git(["remote", "get-url", "origin"]), server.path, "A failed attempt changes nothing")

        XCTAssertFalse(GitActions.switchRemoteAndPush(at: work, to: "--upload-pack=evil").ok)
        XCTAssertEqual(git(["remote", "get-url", "origin"]), server.path)
    }

    func testPublishToUnboundAccountFailsAndOffersTheBrowser() {
        let account = GitAccount(kind: .gitlab, host: "gitlab.com", owner: "", access: .none("This Mac's SSH key is not added here"))
        let result = GitActions.publish(project, to: account, name: "notes", isPrivate: true)

        XCTAssertFalse(result.success)
        XCTAssertEqual(result.fallback, account.bindPage)
        XCTAssertEqual(git(["remote"]), "")
    }

    func testPublishRefusesNameThatCannotBeUsed() {
        let account = GitAccount(kind: .gitlab, host: "gitlab.com", owner: "anna", access: .ssh)
        let result = GitActions.publish(project, to: account, name: "日本語", isPrivate: true)

        XCTAssertFalse(result.success)
        XCTAssertEqual(git(["remote"]), "")
    }
}

/// The repository client: what it offers when there is no server.
final class RepoWithoutServerTests: XCTestCase {

    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("devclean-noserver-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func makeRepo(_ name: String) throws -> URL {
        let url = root.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        for arguments in [["init", "-b", "main"], ["config", "user.email", "tests@devclean.local"], ["config", "user.name", "Tests"]] {
            Shell.run("/usr/bin/git", ["-C", url.path] + arguments, timeout: 30)
        }
        try "hello".write(to: url.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        Shell.run("/usr/bin/git", ["-C", url.path, "add", "-A"], timeout: 30)
        Shell.run("/usr/bin/git", ["-C", url.path, "commit", "-m", "first"], timeout: 30)
        return url
    }

    @MainActor
    func testClientKnowsWhenThereIsNowhereToPush() throws {
        let url = try makeRepo("alone")
        let model = RepoModel()
        model.loadSynchronously(DevProject(url: url, name: "alone"))
        XCTAssertFalse(model.hasRemote)

        // This used to run `git push -u origin main` and fail with "origin does not appear…".
        model.push()
        XCTAssertNil(model.busy)
        XCTAssertEqual(model.log?.success, false)
        XCTAssertEqual(model.log?.title, "Nowhere to push")

        Shell.run("/usr/bin/git", ["-C", url.path, "remote", "add", "origin", root.appendingPathComponent("server.git").path], timeout: 30)
        model.loadSynchronously(DevProject(url: url, name: "alone"))
        XCTAssertTrue(model.hasRemote)
    }

    func testDirtyNestedRepositoryIsRecognized() throws {
        let text = """
        diff --git a/ios b/ios
        --- a/ios
        +++ b/ios
        @@ -1 +1 @@
        -Subproject commit bfd3e151d149784a25cdcd7bd83dc59b78bf801b
        +Subproject commit bfd3e151d149784a25cdcd7bd83dc59b78bf801b-dirty
        """
        XCTAssertEqual(GitDiffParser.parse(text).first?.isDirtySubmodule, true)

        let moved = text.replacingOccurrences(of: "b78bf801b-dirty", with: "000000000")
        XCTAssertEqual(GitDiffParser.parse(moved).first?.isDirtySubmodule, false,
                       "The nested repository simply moved to another commit — that is staged as usual")
    }

    /// The folder in settings is written in a different case than on disk, and on top of that
    /// it lies inside another folder from the list. The project must be found once.
    func testSameFolderInDifferentCaseIsScannedOnce() throws {
        _ = try makeRepo("projects/notes")
        let wrongCase = root.appendingPathComponent("Projects")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: wrongCase.path), "The disk is case-sensitive")

        let found = ProjectScanner.discover(roots: [wrongCase, root, root.appendingPathComponent("projects")],
                                            maxDepth: 4, excludedNames: [])
        XCTAssertEqual(found.map(\.lastPathComponent), ["notes"])
        XCTAssertEqual(found.first?.deletingLastPathComponent().lastPathComponent, "projects", "The name is as on disk")

        var settings = AppSettings()
        settings.rootPaths = [wrongCase.path, root.appendingPathComponent("projects").path]
        XCTAssertEqual(settings.roots.count, 1)
    }
}
