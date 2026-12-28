import XCTest
@testable import DevClean

final class ActivityLevelTests: XCTestCase {

    func testThresholds() {
        XCTAssertEqual(ActivityLevel.from(days: 0), .active)
        XCTAssertEqual(ActivityLevel.from(days: 13), .active)
        XCTAssertEqual(ActivityLevel.from(days: 14), .recent)
        XCTAssertEqual(ActivityLevel.from(days: 59), .recent)
        XCTAssertEqual(ActivityLevel.from(days: 60), .dormant)
        XCTAssertEqual(ActivityLevel.from(days: 179), .dormant)
        XCTAssertEqual(ActivityLevel.from(days: 180), .stale)
        XCTAssertEqual(ActivityLevel.from(days: 364), .stale)
        XCTAssertEqual(ActivityLevel.from(days: 365), .abandoned)
        XCTAssertEqual(ActivityLevel.from(days: 4000), .abandoned)
    }

    func testCleanWeightGrowsWithNeglect() {
        let levels = ActivityLevel.allCases
        for (lhs, rhs) in zip(levels, levels.dropFirst()) {
            XCTAssertLessThan(lhs.cleanWeight, rhs.cleanWeight)
        }
    }

    func testOrderingIsUsableAsThreshold() {
        XCTAssertTrue(ActivityLevel.abandoned >= .dormant)
        XCTAssertTrue(ActivityLevel.stale >= .dormant)
        XCTAssertFalse(ActivityLevel.active >= .dormant)
        XCTAssertFalse(ActivityLevel.recent >= .dormant)
    }
}

final class DevProjectTests: XCTestCase {

    private func project(name: String = "demo",
                         total: Int64 = 1000,
                         junk: [JunkEntry] = [],
                         git: GitInfo = GitInfo(),
                         lastChange: Date = Date()) -> DevProject {
        var project = DevProject(url: URL(fileURLWithPath: "/tmp/\(name)"), name: name)
        project.totalSize = total
        project.junk = junk
        project.git = git
        project.lastSourceChange = lastChange
        return project
    }

    private func entry(_ name: String, size: Int64) -> JunkEntry {
        JunkEntry(path: URL(fileURLWithPath: "/tmp/demo/\(name)"),
                  ruleName: name, ecosystem: .node, confidence: .high,
                  restoreHint: "npm install", size: size)
    }

    func testSourceSizeExcludesJunk() {
        let subject = project(total: 1000, junk: [entry("node_modules", size: 700)])
        XCTAssertEqual(subject.junkSize, 700)
        XCTAssertEqual(subject.sourceSize, 300)
        XCTAssertEqual(subject.junkFraction, 0.7, accuracy: 0.0001)
    }

    func testSourceSizeNeverGoesNegative() {
        // du for the project and for the junk run at different moments — the sums may diverge.
        let subject = project(total: 100, junk: [entry("node_modules", size: 500)])
        XCTAssertEqual(subject.sourceSize, 0)
    }

    func testIssuesForFolderWithoutGit() {
        let subject = project(git: GitInfo(isRepo: false))
        XCTAssertEqual(subject.issues, [.noRepo])
        XCTAssertEqual(subject.riskScore, 2)
    }

    func testIssuesForRepoWithoutRemote() {
        var git = GitInfo(isRepo: true)
        git.commitCount = 5
        git.dirtyFiles = 3
        let subject = project(git: git)
        XCTAssertTrue(subject.issues.contains(.noRemote))
        XCTAssertTrue(subject.issues.contains(.uncommitted))
        XCTAssertFalse(subject.issues.contains(.noRepo))
    }

    func testEmptyRepoReportsNoCommitsNotNoRemote() {
        let git = GitInfo(isRepo: true, commitCount: 0)
        let subject = project(git: git)
        XCTAssertEqual(subject.issues, [.noCommits])
    }

    func testCleanRepoHasNoIssues() {
        var git = GitInfo(isRepo: true)
        git.commitCount = 10
        git.remoteURL = "git@github.com:user/repo.git"
        git.ahead = 0
        XCTAssertTrue(project(git: git).issues.isEmpty)
    }

    func testLastActivityTakesLatestOfCommitAndFile() {
        let old = Date(timeIntervalSinceNow: -100 * 86400)
        let fresh = Date(timeIntervalSinceNow: -2 * 86400)
        var git = GitInfo(isRepo: true)
        git.commitCount = 1
        git.lastCommit = old
        let subject = project(git: git, lastChange: fresh)
        XCTAssertEqual(subject.lastActivity.timeIntervalSince1970, fresh.timeIntervalSince1970, accuracy: 1)
        XCTAssertEqual(subject.activity, .active)
    }

    func testDownloadedArchiveDetection() {
        var archive = project(name: "awesome-lib-main", git: GitInfo(isRepo: false))
        XCTAssertTrue(archive.looksLikeDownloadedArchive)

        archive.git = GitInfo(isRepo: true, commitCount: 3)
        XCTAssertFalse(archive.looksLikeDownloadedArchive, "A clone with history does not count as an archive")

        XCTAssertFalse(project(name: "domain-main-service").looksLikeDownloadedArchive)
        XCTAssertFalse(project(name: "maintenance").looksLikeDownloadedArchive)
    }
}

final class NamingTests: XCTestCase {

    func testNormalizedStripsCopySuffixes() {
        XCTAssertEqual(ProjectNaming.normalized("my-app-main"), "my-app")
        XCTAssertEqual(ProjectNaming.normalized("My-App copy"), "my-app")
        XCTAssertEqual(ProjectNaming.normalized("my-app 2"), "my-app")
        XCTAssertEqual(ProjectNaming.normalized("my-app-master"), "my-app")
        XCTAssertEqual(ProjectNaming.normalized("my-app_old"), "my-app")
        XCTAssertEqual(ProjectNaming.normalized("plain"), "plain")
    }

    func testNormalizedRemoteUnifiesSshAndHttps() {
        let ssh = ProjectNaming.normalizedRemote("git@github.com:user/repo.git")
        let https = ProjectNaming.normalizedRemote("https://github.com/user/repo")
        let httpsGit = ProjectNaming.normalizedRemote("https://github.com/User/Repo.git")
        XCTAssertEqual(ssh, "github.com/user/repo")
        XCTAssertEqual(https, ssh)
        XCTAssertEqual(httpsGit, ssh)
    }

    func testNormalizedRemoteDropsCredentials() {
        XCTAssertEqual(ProjectNaming.normalizedRemote("https://token@github.com/user/repo.git"),
                       "github.com/user/repo")
    }
}

final class DuplicateDetectionTests: XCTestCase {

    private func project(_ path: String, remote: String? = nil) -> DevProject {
        var project = DevProject(url: URL(fileURLWithPath: path),
                                 name: (path as NSString).lastPathComponent)
        if let remote {
            project.git = GitInfo(isRepo: true, commitCount: 1, remoteURL: remote)
        }
        return project
    }

    func testSameRemoteIsDuplicate() {
        var projects = [project("/a/app", remote: "git@github.com:me/app.git"),
                        project("/b/app-copy", remote: "https://github.com/me/app")]
        ProjectScanner.markDuplicates(&projects)
        XCTAssertTrue(projects.allSatisfy(\.isDuplicate))
        XCTAssertEqual(projects[0].duplicateKey, projects[1].duplicateKey)
    }

    func testGenericNamesAreNotDuplicates() {
        // frontend/backend are in every other monorepo — these are not copies.
        var projects = [project("/a/frontend"), project("/b/frontend"), project("/c/backend")]
        ProjectScanner.markDuplicates(&projects)
        XCTAssertTrue(projects.allSatisfy { !$0.isDuplicate })
    }

    func testDistinctNamesAreNotDuplicates() {
        var projects = [project("/a/alpha"), project("/b/beta")]
        ProjectScanner.markDuplicates(&projects)
        XCTAssertTrue(projects.allSatisfy { !$0.isDuplicate })
    }

    /// Typical case: a clone with a remote lives in one place, and its copy,
    /// downloaded as an archive, in another. There is no shared key, but it is the same thing.
    func testCloneAndCopyWithoutGitAreGroupedTogether() {
        var projects = [project("/work/tasker", remote: "git@github.com:me/tasker.git"),
                        project("/downloads/tasker-main")]
        ProjectScanner.markDuplicates(&projects)
        XCTAssertTrue(projects.allSatisfy(\.isDuplicate))
        XCTAssertEqual(projects[0].duplicateKey, projects[1].duplicateKey)
    }

    func testDifferentRemotesWithSameNameFallBackToNameKey() {
        var projects = [project("/a/api-gateway", remote: "git@github.com:me/one.git"),
                        project("/b/api-gateway", remote: "git@github.com:me/two.git")]
        ProjectScanner.markDuplicates(&projects)
        XCTAssertEqual(projects[0].duplicateKey, "name:api-gateway")
    }

    func testSameNormalizedNameIsDuplicate() {
        var projects = [project("/a/tasker"), project("/b/tasker-main")]
        ProjectScanner.markDuplicates(&projects)
        XCTAssertTrue(projects.allSatisfy(\.isDuplicate))
    }
}
