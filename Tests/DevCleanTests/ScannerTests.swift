import XCTest
@testable import DevClean

/// Integration checks on the real file system: we build a miniature
/// working directory in a temporary folder and run it through the scanner.
final class ScannerTests: XCTestCase {

    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("devclean-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    // MARK: Helpers

    @discardableResult
    private func makeDir(_ path: String) -> URL {
        let url = root.appendingPathComponent(path)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @discardableResult
    private func makeFile(_ path: String, bytes: Int = 64) -> URL {
        let url = root.appendingPathComponent(path)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: url.path, contents: Data(repeating: 0x41, count: bytes))
        return url
    }

    private func scan(depth: Int = 4) -> [DevProject] {
        ProjectScanner.scan(roots: [root], maxDepth: depth, excludedNames: []) { _ in }
    }

    // MARK: Tests

    func testFindsNodeProjectAndItsJunk() throws {
        makeFile("web/package.json", bytes: 100)
        makeFile("web/src/index.js")
        makeFile("web/node_modules/left-pad/index.js", bytes: 4096)
        makeFile("web/dist/bundle.js", bytes: 2048)

        let projects = scan()
        let web = try XCTUnwrap(projects.first { $0.name == "web" })

        XCTAssertTrue(web.ecosystems.contains(.node))
        XCTAssertEqual(Set(web.junk.map(\.ruleName)), ["node_modules", "dist"])
        XCTAssertGreaterThan(web.junkSize, 0)
        XCTAssertGreaterThan(web.totalSize, web.junkSize)
    }

    func testDoesNotDescendIntoDiscoveredProject() throws {
        // A package inside node_modules must not become a separate "project".
        makeFile("app/package.json")
        makeFile("app/node_modules/some-lib/package.json")

        let projects = scan()
        XCTAssertEqual(projects.filter { $0.name == "some-lib" }.count, 0)
        XCTAssertEqual(projects.filter { $0.name == "app" }.count, 1)
    }

    func testStandaloneBuildDirectoryIsNotTreatedAsJunk() throws {
        // Neither package.json nor gradle — "build" here is just a folder with files.
        makeFile("notes/README.md")
        makeFile("notes/build/manual.txt", bytes: 2048)
        makeFile("notes/Cargo.toml")   // makes the directory a project, but there are no build markers

        let projects = scan()
        let notes = try XCTUnwrap(projects.first { $0.name == "notes" })
        XCTAssertFalse(notes.junk.contains { $0.ruleName == "build" },
                       "build without a build system marker must not be deleted")
    }

    func testGradleBuildIsJunk() throws {
        makeFile("service/build.gradle.kts")
        makeFile("service/build/libs/app.jar", bytes: 4096)

        let projects = scan()
        let service = try XCTUnwrap(projects.first { $0.name == "service" })
        XCTAssertTrue(service.junk.contains { $0.ruleName == "build" })
    }

    func testNestedJunkIsFoundInMonorepoWorkspace() throws {
        makeFile("mono/package.json")
        makeFile("mono/packages/ui/package.json")
        makeFile("mono/packages/ui/node_modules/dep/index.js", bytes: 2048)

        let projects = scan()
        let mono = try XCTUnwrap(projects.first { $0.name == "mono" })
        XCTAssertTrue(mono.junk.contains { $0.path.path.contains("packages/ui/node_modules") })
    }

    /// Directories from the skip list and everything deeper than the walk limit used to
    /// simply drop out of the total — the project looked lighter than it is.
    func testSkippedDirectoriesStillCountTowardsTotal() throws {
        makeFile("php-app/Cargo.toml")              // makes the directory a project
        makeFile("php-app/src/main.rs", bytes: 1_000)
        // vendor is in the "do not enter" list, but without composer.json it is not junk
        makeFile("php-app/vendor/lib/huge.bin", bytes: 400_000)

        let projects = scan()
        let app = try XCTUnwrap(projects.first { $0.name == "php-app" })
        XCTAssertFalse(app.junk.contains { $0.ruleName == "vendor" },
                       "Without composer.json vendor is not junk")
        XCTAssertGreaterThan(app.totalSize, 380_000,
                             "The size of vendor must be included in the project total")
    }

    func testFilesBelowDepthLimitAreCounted() throws {
        makeFile("deep/package.json")
        let deepPath = (0..<12).map { "level\($0)" }.joined(separator: "/")
        makeFile("deep/\(deepPath)/payload.bin", bytes: 300_000)

        let projects = scan()
        let deep = try XCTUnwrap(projects.first { $0.name == "deep" })
        XCTAssertGreaterThan(deep.totalSize, 280_000,
                             "Files deeper than the walk limit must be measured through du")
    }

    func testTotalIsCloseToDu() throws {
        makeFile("sized/package.json")
        makeFile("sized/src/a.js", bytes: 200_000)
        makeFile("sized/node_modules/dep/b.js", bytes: 500_000)

        let projects = scan()
        let project = try XCTUnwrap(projects.first { $0.name == "sized" })
        let reference = DiskSizer.measure([project.url.path])[project.url.path] ?? 0
        XCTAssertGreaterThan(reference, 0)
        let delta = abs(Double(project.totalSize - reference)) / Double(reference)
        XCTAssertLessThan(delta, 0.1, "Differs from du by more than 10%")
    }

    func testFolderWithoutMarkersIsNotAProject() {
        makeFile("just-files/a.txt")
        makeFile("just-files/b.txt")
        XCTAssertTrue(scan().filter { $0.name == "just-files" }.isEmpty)
    }

    func testGitRepositoryWithoutMarkersIsStillAProject() {
        makeDir("bare/.git")
        makeFile("bare/notes.md")
        XCTAssertEqual(scan().filter { $0.name == "bare" }.count, 1)
    }

    func testMaxDepthLimitsSearch() {
        makeFile("a/b/c/d/e/deep/package.json")
        XCTAssertTrue(ProjectScanner.discover(roots: [root], maxDepth: 2, excludedNames: []).isEmpty)
        XCTAssertFalse(ProjectScanner.discover(roots: [root], maxDepth: 7, excludedNames: []).isEmpty)
    }

    func testExcludedNamesAreSkipped() {
        makeFile("skipme/app/package.json")
        let found = ProjectScanner.discover(roots: [root], maxDepth: 5, excludedNames: ["skipme"])
        XCTAssertTrue(found.isEmpty)
    }
}

final class DiskSizerTests: XCTestCase {

    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("devclean-du-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testMeasureReturnsSizePerPath() throws {
        let first = root.appendingPathComponent("one")
        let second = root.appendingPathComponent("two")
        try FileManager.default.createDirectory(at: first, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: second, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: first.appendingPathComponent("big.bin").path,
                                       contents: Data(repeating: 0, count: 300_000))
        FileManager.default.createFile(atPath: second.appendingPathComponent("small.bin").path,
                                       contents: Data(repeating: 0, count: 1_000))

        let sizes = DiskSizer.measure([first.path, second.path])
        XCTAssertEqual(sizes.count, 2)
        XCTAssertGreaterThan(sizes[first.path] ?? 0, 200_000)
        XCTAssertGreaterThan(sizes[second.path] ?? 0, 0)
        XCTAssertGreaterThan(sizes[first.path] ?? 0, sizes[second.path] ?? 0)
    }

    func testMissingPathYieldsZeroInsteadOfMissingKey() {
        let ghost = root.appendingPathComponent("does-not-exist").path
        XCTAssertEqual(DiskSizer.measure([ghost])[ghost], 0)
    }

    func testEmptyInputIsHandled() {
        XCTAssertTrue(DiskSizer.measure([]).isEmpty)
        XCTAssertTrue(DiskSizer.sizes(of: []).isEmpty)
    }

    func testChunkedSplitsEvenly() {
        XCTAssertEqual(Array(1...5).chunked(into: 2).map(\.count), [2, 2, 1])
        XCTAssertEqual(Array(1...4).chunked(into: 10).map(\.count), [4])
        XCTAssertTrue([Int]().chunked(into: 3).isEmpty)
    }
}

final class GitInspectorTests: XCTestCase {

    private var repo: URL!

    override func setUpWithError() throws {
        repo = FileManager.default.temporaryDirectory
            .appendingPathComponent("devclean-git-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: repo)
    }

    private func git(_ arguments: [String]) {
        Shell.run("/usr/bin/git", ["-C", repo.path] + arguments, timeout: 30)
    }

    func testPlainFolderIsNotARepo() {
        let info = GitInspector.inspect(repo)
        XCTAssertFalse(info.isRepo)
        XCTAssertFalse(info.hasRemote)
    }

    func testFreshRepoHasNoCommits() {
        git(["init", "-b", "main"])
        let info = GitInspector.inspect(repo)
        XCTAssertTrue(info.isRepo)
        XCTAssertTrue(info.isEmptyRepo)
        XCTAssertEqual(info.commitCount, 0)
    }

    func testDirtyFilesAreCounted() throws {
        git(["init", "-b", "main"])
        git(["config", "user.email", "test@example.com"])
        git(["config", "user.name", "Test"])
        try "hello".write(to: repo.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        git(["add", "-A"])
        git(["commit", "-m", "first"])

        var info = GitInspector.inspect(repo)
        XCTAssertEqual(info.commitCount, 1)
        XCTAssertEqual(info.dirtyFiles, 0)
        XCTAssertEqual(info.branch, "main")
        XCTAssertNotNil(info.lastCommit)
        XCTAssertFalse(info.hasRemote)
        XCTAssertEqual(info.ahead, -1, "upstream is not configured")

        try "changed".write(to: repo.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        try "new".write(to: repo.appendingPathComponent("b.txt"), atomically: true, encoding: .utf8)
        info = GitInspector.inspect(repo)
        XCTAssertEqual(info.dirtyFiles, 2)
    }

    func testRemoteIsRead() {
        git(["init", "-b", "main"])
        git(["remote", "add", "origin", "git@github.com:me/demo.git"])
        let info = GitInspector.inspect(repo)
        XCTAssertTrue(info.hasRemote)
        XCTAssertEqual(info.remoteURL, "git@github.com:me/demo.git")
    }
}
