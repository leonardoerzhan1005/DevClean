import Foundation
import SwiftUI
import AppKit

enum AppSection: String, CaseIterable, Identifiable {
    case dashboard, activity, projects, findings, caches, simulators, git, repo
    case diskMap, bigFiles, apps, system
    case settings

    static let developerGroup: [AppSection] = [.projects, .findings, .caches, .simulators, .git, .repo]
    static let systemGroup: [AppSection] = [.diskMap, .bigFiles, .apps, .system]

    /// `DevClean --open=diskmap` — open the app straight on the given section.
    /// Handy for both debugging and shortcuts.
    static var requestedAtLaunch: AppSection? {
        guard let argument = CommandLine.arguments.first(where: { $0.hasPrefix("--open=") }) else { return nil }
        let name = String(argument.dropFirst("--open=".count)).lowercased()
        return AppSection.allCases.first { $0.rawValue.lowercased() == name }
    }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: return "Overview"
        case .activity: return "My Activity"
        case .projects: return "Projects"
        case .findings: return "Findings"
        case .caches: return "Caches"
        case .simulators: return "Simulators"
        case .git: return "Git Health"
        case .repo: return "Repository"
        case .diskMap: return "Disk Map"
        case .bigFiles: return "Large Files"
        case .apps: return "Apps"
        case .system: return "System Junk"
        case .settings: return "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .dashboard: return "gauge.with.dots.needle.67percent"
        case .activity: return "chart.bar.fill"
        case .projects: return "folder.fill.badge.gearshape"
        case .findings: return "lightbulb.fill"
        case .caches: return "shippingbox.fill"
        case .simulators: return "iphone.gen3"
        case .git: return "arrow.triangle.branch"
        case .repo: return "arrow.triangle.pull"
        case .diskMap: return "magnifyingglass"
        case .bigFiles: return "doc.viewfinder.fill"
        case .apps: return "square.stack.3d.down.right.fill"
        case .system: return "trash.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

enum ProjectSort: String, CaseIterable, Identifiable {
    case recommended, junk, size, activity, name, risk

    var id: String { rawValue }

    var title: String {
        switch self {
        case .recommended: return "Recommended"
        case .junk: return "Junk size"
        case .size: return "Total size"
        case .activity: return "Last activity"
        case .name: return "Name"
        case .risk: return "Git risk"
        }
    }
}

@MainActor
final class AppModel: ObservableObject {

    @Published var section: AppSection = AppSection.requestedAtLaunch ?? .dashboard

    @Published var projects: [DevProject] = []
    @Published var cacheGroups: [CacheGroup] = []
    @Published var simulators = SimulatorSnapshot()
    @Published var docker = DockerStatus()

    @Published var bigFiles: [BigFile] = []
    @Published var isScanningBigFiles = false
    @Published var bigFilesMinimumMB = 100
    @Published var bigFilesOlderThanMonths = 0
    @Published var bigFilesShowBuildOutput = false

    @Published var appsSnapshot = AppsSnapshot()
    @Published var isScanningApps = false
    @Published var isEnrichingApps = false

    @Published var systemJunk = SystemJunkSnapshot()
    @Published var isScanningSystem = false

    @Published var diskMapRoot: DiskNode? = nil
    /// What to build from the map's start screen: nil — the home folder.
    @Published var diskMapTarget: URL? = nil
    @Published var diskMapCurrent: DiskNode? = nil
    @Published var isLoadingMap = false
    @Published var mapMeasured = 0
    @Published var mapTotal = 0
    /// DiskNode is a class, and SwiftUI won't notice its changes on its own.
    @Published var mapRevision: UInt64 = 0
    @Published var sideProgress = ScanProgress()
    @Published var volume = VolumeInfo.current()

    @Published var isScanning = false
    @Published var progress = ScanProgress()
    @Published var stages: [ScanStage] = ScanStage.initial
    @Published var scanStartedAt: Date? = nil
    @Published var lastScan: Date?
    @Published var hasScannedOnce = false

    @Published var isCleaning = false
    @Published var cleanStatus = ""
    /// Fraction done in the current cleanup — for the arc on the round button.
    @Published var cleanFraction: Double = 0
    /// Every cleanup result also goes into "My Activity".
    @Published var outcome: CleanupOutcome? {
        didSet {
            guard let o = outcome, o.freed > 0 || o.removed > 0 else { return }
            recordActivity(.init(date: o.date, kind: .clean, section: section.rawValue,
                                 bytes: o.freed, items: o.removed))
        }
    }

    @Published var activity: [ActivityEntry] = ActivityLog.load()

    func recordActivity(_ entry: ActivityEntry) {
        activity.append(entry)
        if !Self.isSnapshot { ActivityLog.save(activity) }
    }

    private static let isSnapshot = CommandLine.arguments.contains { $0.hasPrefix("--snapshot=") }

    @Published var selection: Set<String> = []

    // Git actions
    /// The client screen: one open working copy with its own state.
    let repoModel = RepoModel()
    @Published var gitBusyProject: String? = nil
    @Published var gitLog: GitActionLog? = nil
    @Published var ghState: GitActions.GhState = .notInstalled
    /// Servers and accounts this Mac is connected to or can connect to.
    @Published var gitAccounts: [GitAccount] = []
    /// GitHub sign-in with a code in the browser.
    let githubLogin = GitHubLogin()
    @Published var gitIdentityConfigured = true

    @Published var projectSort: ProjectSort = .recommended
    @Published var projectSearch = ""
    @Published var activityFilter: ActivityLevel? = nil
    @Published var showOnlyWithJunk = true

    @Published var settings = AppSettings.load() {
        didSet {
            // SwiftUI writes back through bindings with the same value. Without this
            // check every such write saved JSON to UserDefaults and
            // published a change — the scene rebuilt and wrote again.
            guard settings != oldValue else { return }
            settings.save()
            // The `App` body listens only to this flag — see MenuBarVisibility.
            MenuBarVisibility.shared.set(settings.showMenuBarIcon)
        }
    }

    init() {
        MenuBarVisibility.shared.set(settings.showMenuBarIcon)
    }

    // MARK: - Derived values

    var projectJunkTotal: Int64 { projects.reduce(0) { $0 + $1.junkSize } }
    var cachesTotal: Int64 { cacheGroups.reduce(0) { $0 + $1.size } }
    var deletableCachesTotal: Int64 {
        cacheGroups.flatMap(\.items).filter(\.deletable).reduce(0) { $0 + $1.size }
    }
    var simulatorsTotal: Int64 { simulators.totalDeviceSize + simulators.androidSize }
    var unavailableSimTotal: Int64 { simulators.unavailable.reduce(0) { $0 + $1.size } }

    /// System junk is counted only after its section has been opened:
    /// showing a number in the overview that was never measured is dishonest.
    var systemJunkTotal: Int64 {
        systemJunk.groups.flatMap(\.items).filter { $0.deletable && $0.risk != .careful }
            .reduce(0) { $0 + $1.size }
    }

    var reclaimableTotal: Int64 {
        projectJunkTotal + deletableCachesTotal + unavailableSimTotal + systemJunkTotal
    }

    var projectsAtRisk: [DevProject] { projects.filter { !$0.issues.isEmpty } }

    var downloadedArchives: [DevProject] {
        projects.filter(\.looksLikeDownloadedArchive).sorted { $0.totalSize > $1.totalSize }
    }

    /// Groups of copies of one project: within a group the freshest comes first.
    var duplicateGroups: [(key: String, projects: [DevProject])] {
        let grouped = Dictionary(grouping: projects.filter(\.isDuplicate)) { $0.duplicateKey ?? "" }
        return grouped
            .map { (key: $0.key, projects: $0.value.sorted { $0.lastActivity > $1.lastActivity }) }
            .filter { $0.projects.count > 1 }
            .sorted { lhs, rhs in
                lhs.projects.dropFirst().reduce(0) { $0 + $1.totalSize }
                    > rhs.projects.dropFirst().reduce(0) { $0 + $1.totalSize }
            }
    }

    var abandonedHeavy: [DevProject] {
        projects.filter(\.isAbandonedAndHeavy).sorted { $0.totalSize > $1.totalSize }
    }

    var findingsCount: Int {
        downloadedArchives.count + duplicateGroups.count + abandonedHeavy.count
    }

    /// How much is freed if all findings are dealt with.
    var findingsPotential: Int64 {
        let archives = downloadedArchives.reduce(0) { $0 + $1.totalSize }
        let copies = duplicateGroups.reduce(0) { sum, group in
            sum + group.projects.dropFirst().reduce(0) { $0 + $1.totalSize }
        }
        return archives + copies
    }
    var projectsWithoutGit: [DevProject] { projects.filter { !$0.git.isRepo } }
    var projectsWithoutRemote: [DevProject] { projects.filter { $0.git.isRepo && !$0.git.hasRemote && !$0.git.isEmptyRepo } }
    var projectsDirty: [DevProject] { projects.filter { $0.git.dirtyFiles > 0 } }
    var projectsUnpushed: [DevProject] { projects.filter { $0.git.ahead > 0 } }

    /// What we offer to clean "in one click".
    var recommendedTargets: [Cleaner.Target] {
        var targets: [Cleaner.Target] = []
        let minActivity: ActivityLevel = settings.includeActiveProjectsInQuickClean ? .active : .dormant
        for project in projects where project.activity >= minActivity {
            for entry in project.junk where entry.confidence >= .medium {
                targets.append(Cleaner.Target(url: entry.path, size: entry.size,
                                              childrenOnly: false,
                                              label: "\(project.name)/\(entry.name)"))
            }
        }
        for item in cacheGroups.flatMap(\.items) where item.deletable && item.risk == .safe {
            targets.append(Cleaner.Target(url: item.path, size: item.size,
                                          childrenOnly: item.childrenOnly, label: item.title))
        }
        return targets
    }

    var recommendedSize: Int64 { recommendedTargets.reduce(0) { $0 + $1.size } }

    var selectedTargets: [Cleaner.Target] {
        var targets: [Cleaner.Target] = []
        for project in projects {
            for entry in project.junk where selection.contains(entry.id) {
                targets.append(Cleaner.Target(url: entry.path, size: entry.size,
                                              childrenOnly: false,
                                              label: "\(project.name)/\(entry.name)"))
            }
        }
        for item in allCacheItems where selection.contains(item.id) && item.deletable {
            targets.append(Cleaner.Target(url: item.path, size: item.size,
                                          childrenOnly: item.childrenOnly, label: item.title))
        }
        for file in bigFiles where selection.contains(file.id) {
            targets.append(Cleaner.Target(url: file.url, size: file.size, label: file.name))
        }
        return targets
    }

    var filteredBigFiles: [BigFile] {
        var list = bigFilesShowBuildOutput ? bigFiles : bigFiles.filter { !$0.isInsideBuildOutput }
        if bigFilesOlderThanMonths > 0 {
            let threshold = Date(timeIntervalSinceNow: -Double(bigFilesOlderThanMonths) * 30 * 86400)
            list = list.filter { $0.modified < threshold }
        }
        return list
    }

    var allCacheItems: [CacheItem] {
        (cacheGroups + systemJunk.groups).flatMap { group in group.items.flatMap { [$0] + $0.children } }
    }

    var selectedSize: Int64 { selectedTargets.reduce(0) { $0 + $1.size } }
    var selectedCount: Int { selectedTargets.count }

    var filteredProjects: [DevProject] {
        var list = projects
        if showOnlyWithJunk { list = list.filter { $0.junkSize > 0 } }
        if let level = activityFilter { list = list.filter { $0.activity == level } }
        let query = projectSearch.trimmingCharacters(in: .whitespaces).lowercased()
        if !query.isEmpty {
            list = list.filter { $0.name.lowercased().contains(query) || $0.displayPath.lowercased().contains(query) }
        }
        switch projectSort {
        case .recommended: list.sort { $0.cleanScore > $1.cleanScore }
        case .junk:        list.sort { $0.junkSize > $1.junkSize }
        case .size:        list.sort { $0.totalSize > $1.totalSize }
        case .activity:    list.sort { $0.lastActivity < $1.lastActivity }
        case .name:        list.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .risk:        list.sort { ($0.riskScore, $0.junkSize) > ($1.riskScore, $1.junkSize) }
        }
        return list
    }

    // MARK: - Scanning

    func scan() {
        guard !isScanning else { return }
        scanGeneration &+= 1
        let gen = scanGeneration
        isScanning = true
        selection.removeAll()
        outcome = nil
        stages = ScanStage.initial
        scanStartedAt = Date()
        progress = ScanProgress(phase: "Starting", detail: "", fraction: 0)

        let roots = settings.roots
        let depth = settings.maxDepth
        let excluded = Set(settings.excludedNames)
        let model = self

        // Four independent data sources. They used to run one after another,
        // and the user waited for the sum; now — for the longest of them.
        let tick: @Sendable (String, String, Double) -> Void = { id, detail, fraction in
            Task { @MainActor in
                guard model.scanGeneration == gen else { return }
                model.update(stage: id, state: .running, detail: detail, fraction: fraction)
            }
        }

        Task.detached(priority: .userInitiated) {
            await withTaskGroup(of: Void.self) { group in

                group.addTask {
                    tick("projects", "looking for projects in work folders", 0.02)
                    let projects = ProjectScanner.scan(roots: roots,
                                                       maxDepth: depth,
                                                       excludedNames: excluded) { progress in
                        tick("projects", progress.detail.isEmpty ? progress.phase : progress.detail, progress.fraction)
                    }
                    let junk = projects.reduce(0) { $0 + $1.junkSize }
                    await MainActor.run {
                guard model.scanGeneration == gen else { return }
                        model.projects = projects
                        model.update(stage: "projects", state: .done, detail: "", fraction: 1,
                                     summary: "\(plural(projects.count, "project", "projects")) · \(junk.formattedBytes) of junk")
                    }
                }

                group.addTask {
                    tick("caches", "checking tool caches", 0.05)
                    let caches = SystemCacheScanner.scan { progress in
                        tick("caches", progress.detail, progress.fraction)
                    }
                    let total = caches.reduce(0) { $0 + $1.size }
                    await MainActor.run {
                guard model.scanGeneration == gen else { return }
                        model.cacheGroups = caches
                        model.update(stage: "caches", state: .done, detail: "", fraction: 1,
                                     summary: "\(plural(caches.count, "group", "groups")) · \(total.formattedBytes)")
                    }
                }

                group.addTask {
                    tick("docker", "asking the daemon", 0.2)
                    let docker = DockerService.scan()
                    await MainActor.run {
                guard model.scanGeneration == gen else { return }
                        model.docker = docker
                        let summary: String
                        switch docker.state {
                        case .notInstalled: summary = "not installed"
                        case .notRunning: summary = "daemon not running"
                        case .ready: summary = "\(docker.totalUsage.formattedBytes) · \(docker.reclaimable.formattedBytes) reclaimable"
                        }
                        model.update(stage: "docker", state: .done, detail: "", fraction: 1, summary: summary)
                    }
                }

                group.addTask {
                    tick("simulators", "querying simctl", 0.1)
                    let sims = SimulatorService.scan { progress in
                        tick("simulators", progress.detail, progress.fraction)
                    }
                    await MainActor.run {
                guard model.scanGeneration == gen else { return }
                        model.simulators = sims
                        model.update(stage: "simulators", state: .done, detail: "", fraction: 1,
                                     summary: "\(plural(sims.devices.count, "device", "devices")) · \(sims.totalDeviceSize.formattedBytes)")
                    }
                }
            }

            let volume = VolumeInfo.current()
            await MainActor.run {
                guard model.scanGeneration == gen else { return }
                model.volume = volume
                model.isScanning = false
                model.hasScannedOnce = true
                model.lastScan = Date()
                model.progress = ScanProgress(phase: "Done", detail: "", fraction: 1)
                model.recordActivity(.init(date: Date(), kind: .scan, section: AppSection.dashboard.rawValue,
                                           bytes: model.reclaimableTotal, items: model.projects.count))
            }
        }
    }

    /// Number of the current scan. "Stop" increments it, and the results
    /// of an interrupted scan still being computed in the background are discarded.
    private(set) var scanGeneration = 0

    /// Stop the scan: what is already shown from last time stays.
    func stopScan() {
        guard isScanning else { return }
        scanGeneration &+= 1
        isScanning = false
        stages = ScanStage.initial
        progress = ScanProgress(phase: "Stopped", detail: "", fraction: 0)
    }

    /// When progress was last published.
    private var lastProgressPublish = Date.distantPast

    func update(stage id: String, state: ScanStage.State, detail: String,
                fraction: Double, summary: String? = nil) {
        guard let index = stages.firstIndex(where: { $0.id == id }) else { return }

        // Intermediate ticks are coalesced: every publish rebuilds the sidebar
        // and the overview, and ten updates a second are enough for the eye. A stage
        // state change and the final summary always go through — they can't be caught up later.
        let isMilestone = state != stages[index].state || summary != nil
        if !isMilestone, Date().timeIntervalSince(lastProgressPublish) < 0.1 {
            return
        }
        lastProgressPublish = Date()

        stages[index].state = state
        stages[index].detail = detail
        stages[index].fraction = max(stages[index].fraction, fraction)
        if let summary { stages[index].summary = summary }
        progress = ScanProgress(phase: stages[index].title, detail: detail, fraction: overallFraction)
    }

    var overallFraction: Double {
        guard !stages.isEmpty else { return 0 }
        return stages.reduce(0) { $0 + ($1.state == .done ? 1 : $1.fraction) } / Double(stages.count)
    }

    var scanElapsed: TimeInterval {
        guard let start = scanStartedAt else { return 0 }
        return Date().timeIntervalSince(start)
    }

    // MARK: - Selection

    func isSelected(_ id: String) -> Bool { selection.contains(id) }

    func toggle(_ id: String) {
        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
    }

    func setSelection(_ ids: [String], on: Bool) {
        if on { selection.formUnion(ids) } else { selection.subtract(ids) }
    }

    func selectRecommended() {
        selection = Set(recommendedTargets.map(\.url.path))
    }

    func clearSelection() { selection.removeAll() }

    // MARK: - Cleanup

    func cleanSelected() { clean(targets: selectedTargets) }

    func quickClean() { clean(targets: recommendedTargets) }

    func clean(targets: [Cleaner.Target]) {
        guard !targets.isEmpty, !isCleaning else { return }
        isCleaning = true
        cleanFraction = 0
        cleanStatus = "Preparing…"
        let toTrash = settings.moveToTrash

        let model = self
        Task.detached(priority: .userInitiated) {
            let result = Cleaner.remove(targets, toTrash: toTrash) { done, total, name in
                Task { @MainActor in
                    model.cleanStatus = "\(done) of \(total) · \(name)"
                    model.cleanFraction = total > 0 ? Double(done) / Double(total) : 0
                }
            }
            await MainActor.run {
                model.isCleaning = false
                model.cleanStatus = ""
                model.outcome = result
                model.selection.removeAll()
                model.volume = VolumeInfo.current()
                // After deleting, rebuild the picture.
                model.refreshAfterClean(removed: targets)
            }
        }
    }

    /// Remove from the model what is no longer on disk — without a full rescan.
    private func refreshAfterClean(removed: [Cleaner.Target]) {
        let fm = FileManager.default
        let gone = Set(removed.map(\.url.path).filter { !fm.fileExists(atPath: $0) })
        guard !gone.isEmpty else { return }
        // The size cache must forget what was deleted, or the next scan will show ghosts.
        SizeCache.shared.forget(paths: Array(gone))
        SizeCache.shared.forget(paths: projects.map(\.url.path))
        SizeCache.shared.save()

        projects.removeAll { gone.contains($0.url.path) }
        bigFiles.removeAll { gone.contains($0.url.path) }
        for g in systemJunk.groups.indices {
            systemJunk.groups[g].items.removeAll { gone.contains($0.path.path) }
        }
        systemJunk.groups.removeAll { $0.items.isEmpty }

        for index in projects.indices {
            let before = projects[index].junk
            let after = before.filter { !gone.contains($0.path.path) }
            if after.count != before.count {
                let freed = before.filter { gone.contains($0.path.path) }.reduce(0) { $0 + $1.size }
                projects[index].junk = after
                projects[index].totalSize = max(0, projects[index].totalSize - freed)
            }
        }
        for g in cacheGroups.indices {
            for i in cacheGroups[g].items.indices {
                let item = cacheGroups[g].items[i]
                if gone.contains(item.path.path) {
                    cacheGroups[g].items[i].size = 0
                    cacheGroups[g].items[i].children = []
                } else if item.childrenOnly && !item.children.isEmpty {
                    cacheGroups[g].items[i].children.removeAll { gone.contains($0.path.path) }
                }
            }
        }
        // A cache with childrenOnly may have been emptied completely — recompute just that one.
        let touched: [CacheItem] = cacheGroups.flatMap(\.items).filter { item in
            guard item.childrenOnly else { return false }
            let prefix = item.path.path + "/"
            return removed.contains { $0.url.path.hasPrefix(prefix) }
        }
        guard !touched.isEmpty else { return }
        let urls = touched.map(\.path)
        let model = self
        Task.detached(priority: .utility) {
            let sizes = DiskSizer.sizes(of: urls)
            await MainActor.run {
                for g in model.cacheGroups.indices {
                    for i in model.cacheGroups[g].items.indices {
                        let path = model.cacheGroups[g].items[i].path.path
                        if let size = sizes[path] { model.cacheGroups[g].items[i].size = size }
                    }
                }
            }
        }
    }

    // MARK: - Sections scanned on demand

    private func reportSide(_ progress: ScanProgress) {
        self.sideProgress = progress
    }

    func scanBigFilesIfNeeded() {
        guard bigFiles.isEmpty, !isScanningBigFiles else { return }
        scanBigFiles()
    }

    func scanBigFiles() {
        guard !isScanningBigFiles else { return }
        isScanningBigFiles = true
        let roots = settings.roots.isEmpty ? [URL(fileURLWithPath: NSHomeDirectory())] : settings.roots
        let minimum = bigFilesMinimumMB
        let model = self

        Task.detached(priority: .userInitiated) {
            let files = BigFilesService.scan(roots: roots, minimumMegabytes: minimum) { progress in
                Task { @MainActor in model.reportSide(progress) }
            } onPartial: { partial in
                Task { @MainActor in model.bigFiles = partial }
            }
            await MainActor.run {
                model.bigFiles = files
                model.isScanningBigFiles = false
            }
        }
    }

    func scanAppsIfNeeded() {
        guard appsSnapshot.apps.isEmpty, !isScanningApps else { return }
        scanApps()
    }

    func scanApps() {
        guard !isScanningApps else { return }
        isScanningApps = true
        let model = self
        Task.detached(priority: .userInitiated) {
            let snapshot = AppsService.scan { progress in
                Task { @MainActor in model.reportSide(progress) }
            } onApps: { apps in
                Task { @MainActor in
                    model.appsSnapshot.apps = apps
                    model.isScanningApps = false
                    model.isEnrichingApps = true
                }
            }
            await MainActor.run {
                model.appsSnapshot = snapshot
                model.isScanningApps = false
                model.isEnrichingApps = false
            }
        }
    }

    func scanSystemJunkIfNeeded() {
        guard systemJunk.groups.isEmpty, !isScanningSystem else { return }
        scanSystemJunk()
    }

    func scanSystemJunk() {
        guard !isScanningSystem else { return }
        isScanningSystem = true
        let model = self
        Task.detached(priority: .userInitiated) {
            let snapshot = SystemJunkService.scan { progress in
                Task { @MainActor in model.reportSide(progress) }
            }
            await MainActor.run {
                model.systemJunk = snapshot
                model.isScanningSystem = false
            }
        }
    }

    // MARK: - Disk map

    func loadDiskMap(at url: URL? = nil) {
        let target = url ?? URL(fileURLWithPath: NSHomeDirectory())
        let root = DiskMapService.makeRoot(target)
        diskMapRoot = root
        diskMapCurrent = root
        load(children: root)
    }

    func drillInto(_ node: DiskNode) {
        guard node.isDirectory else { return }
        if node.isLoaded {
            diskMapCurrent = node
            return
        }
        diskMapCurrent = node
        load(children: node)
    }

    /// The map fills in as results arrive: every measured subdirectory
    /// goes on screen right away instead of waiting for its slowest neighbor.
    private func load(children node: DiskNode) {
        isLoadingMap = true
        mapMeasured = 0
        mapTotal = 0
        let model = self

        Task.detached(priority: .userInitiated) {
            let children = DiskMapService.loadChildren(of: node) { ready, done, total in
                Task { @MainActor in
                    guard model.diskMapCurrent === node else { return }
                    node.children = ready
                    node.size = ready.reduce(0) { $0 + $1.size }
                    model.mapMeasured = done
                    model.mapTotal = total
                    model.mapRevision &+= 1
                }
            }
            await MainActor.run {
                node.children = children
                node.size = children.reduce(0) { $0 + $1.size }
                model.mapRevision &+= 1
                model.isLoadingMap = false
            }
        }
    }

    func mapGoUp() {
        if let parent = diskMapCurrent?.parent { diskMapCurrent = parent }
    }

    // MARK: - Apps

    /// Deleting an app together with its related files. Everything goes to the Trash.
    func uninstall(_ app: InstalledApp, includingLeftovers: Bool) {
        var targets = [Cleaner.Target(url: app.url, size: app.size, label: app.name)]
        if includingLeftovers {
            targets += app.leftovers.map {
                Cleaner.Target(url: $0.url, size: $0.size, label: "\(app.name) · \($0.kind)")
            }
        }
        clean(targets: targets)
        appsSnapshot.apps.removeAll { $0.id == app.id }
    }

    /// Deleting several apps in one go: `clean` does not accept
    /// a second call while the first is running, so the targets are collected together.
    func uninstall(_ apps: [InstalledApp], includingLeftovers: Bool) {
        let targets = apps.flatMap { app -> [Cleaner.Target] in
            var list = [Cleaner.Target(url: app.url, size: app.size, label: app.name)]
            if includingLeftovers {
                list += app.leftovers.map {
                    Cleaner.Target(url: $0.url, size: $0.size, label: "\(app.name) · \($0.kind)")
                }
            }
            return list
        }
        clean(targets: targets)
        let removed = Set(apps.map(\.id))
        appsSnapshot.apps.removeAll { removed.contains($0.id) }
    }

    func removeOrphans(_ orphans: [OrphanLeftover]) {
        let targets = orphans.flatMap { orphan in
            orphan.items.map { Cleaner.Target(url: $0.url, size: $0.size, label: orphan.bundleID) }
        }
        clean(targets: targets)
        let removed = Set(orphans.map(\.id))
        appsSnapshot.orphans.removeAll { removed.contains($0.id) }
    }

    // MARK: - Trash

    func emptyTrash(_ trash: TrashInfo) {
        guard !isCleaning else { return }
        isCleaning = true
        cleanStatus = "Emptying the Trash…"
        let size = trash.size
        let model = self

        Task.detached(priority: .userInitiated) {
            let result = SystemJunkService.empty(trash)
            let updated = SystemJunkService.trashes()
            let volume = VolumeInfo.current()
            await MainActor.run {
                model.isCleaning = false
                model.cleanStatus = ""
                model.systemJunk.trashes = updated
                model.volume = volume
                model.outcome = CleanupOutcome(freed: size, removed: result.removed,
                                               failures: result.failures, movedToTrash: false)
            }
        }
    }

    // MARK: - Docker

    func refreshDocker() {
        let model = self
        Task.detached(priority: .utility) {
            let status = DockerService.scan()
            await MainActor.run { model.docker = status }
        }
    }

    func pruneDocker(_ kind: DockerPrune) {
        guard !isCleaning else { return }
        isCleaning = true
        cleanStatus = "docker \(kind.arguments.joined(separator: " "))"
        let before = docker.totalUsage
        let model = self

        Task.detached(priority: .userInitiated) {
            let result = DockerService.prune(kind)
            let status = DockerService.scan()
            await MainActor.run {
                model.isCleaning = false
                model.cleanStatus = ""
                model.docker = status
                switch result {
                case .success:
                    model.outcome = CleanupOutcome(freed: max(0, before - status.totalUsage),
                                                   removed: 1, failures: [], movedToTrash: false)
                case .failure(let error):
                    model.outcome = CleanupOutcome(freed: 0, removed: 0,
                                                   failures: [error.message], movedToTrash: false)
                }
                model.volume = VolumeInfo.current()
            }
        }
    }

    // MARK: - Whole project folders

    /// Deleting an entire project folder is a separate operation with its own confirmation
    /// in the UI. It never ends up in "quick cleanup".
    func deleteProjectFolders(_ list: [DevProject]) {
        let targets = list.map { Cleaner.Target(url: $0.url, size: $0.totalSize, label: $0.name) }
        clean(targets: targets)
    }

    func archiveAndRemove(_ project: DevProject, to destination: URL, excludingJunk: Bool) {
        guard !isCleaning else { return }
        isCleaning = true
        cleanStatus = "Archiving \(project.name)…"
        let model = self

        Task.detached(priority: .userInitiated) {
            let outcome = ArchiveService.archive(project: project,
                                                 to: destination,
                                                 excludingJunk: excludingJunk)
            switch outcome {
            case .failure(let error):
                await MainActor.run {
                    model.isCleaning = false
                    model.cleanStatus = ""
                    model.outcome = CleanupOutcome(freed: 0, removed: 0,
                                                   failures: ["\(project.name): \(error.message)"],
                                                   movedToTrash: false)
                }
            case .success(let archived):
                await MainActor.run { model.cleanStatus = "Archive ready, removing the folder…" }
                let removal = Cleaner.remove(
                    [Cleaner.Target(url: project.url, size: project.totalSize, label: project.name)],
                    toTrash: true) { _, _, _ in }
                await MainActor.run {
                    model.isCleaning = false
                    model.cleanStatus = ""
                    model.outcome = CleanupOutcome(
                        freed: max(0, removal.freed - archived.archiveSize),
                        removed: removal.removed,
                        failures: removal.failures,
                        movedToTrash: true)
                    model.refreshAfterClean(removed: [Cleaner.Target(url: project.url,
                                                                    size: project.totalSize,
                                                                    label: project.name)])
                }
            }
        }
    }

    // MARK: - Simulators

    func deleteSimulators(_ devices: [SimDevice]) {
        guard !isCleaning else { return }
        isCleaning = true
        cleanStatus = "Deleting simulators…"
        let freed = devices.reduce(0) { $0 + $1.size }

        let model = self
        Task.detached(priority: .userInitiated) {
            var failures: [String] = []
            var removed = 0
            for device in devices {
                await MainActor.run { model.cleanStatus = "Deleting \(device.name)" }
                switch SimulatorService.delete(device) {
                case .success: removed += 1
                case .failure(let error): failures.append("\(device.name): \(error.message)")
                }
            }
            let snapshot = SimulatorService.scan { _ in }
            let volume = VolumeInfo.current()
            let finalFailures = failures
            let finalRemoved = removed
            await MainActor.run {
                model.simulators = snapshot
                model.volume = volume
                model.isCleaning = false
                model.cleanStatus = ""
                model.outcome = CleanupOutcome(freed: freed, removed: finalRemoved,
                                               failures: finalFailures, movedToTrash: false)
            }
        }
    }

    func deleteAndroidEmulators(_ emulators: [AndroidEmulator]) {
        var targets: [Cleaner.Target] = []
        for emulator in emulators {
            targets.append(Cleaner.Target(url: emulator.path, size: emulator.size, label: emulator.name))
            let ini = emulator.path.deletingPathExtension().appendingPathExtension("ini")
            if FileManager.default.fileExists(atPath: ini.path) {
                targets.append(Cleaner.Target(url: ini, size: 0, label: emulator.name))
            }
        }
        clean(targets: targets)
        let removed = Set(emulators.map(\.id))
        simulators.androidEmulators.removeAll { removed.contains($0.id) }
    }

    // MARK: - Repository client

    /// Projects that can be opened in the client at all.
    var repositories: [DevProject] {
        projects.filter { $0.git.isRepo }
            .sorted { $0.lastActivity > $1.lastActivity }
    }

    func openRepo(_ project: DevProject) {
        repoModel.open(project)
        withAnimation(Theme.Motion.snappy) { section = .repo }
    }

    // MARK: - Git actions

    /// Addresses that projects are already connected to.
    var projectRemotes: [String] { projects.compactMap(\.git.remoteURL) }

    /// Where to offer publishing first: wherever most projects already live.
    var preferredGitAccount: GitAccount? {
        GitHosting.preferred(gitAccounts, remotes: projectRemotes)
    }

    /// Connecting through the browser. GitHub uses sign-in with a one-time code,
    /// GitLab a page where this Mac's key is pasted (it is already on the clipboard).
    /// Returns a hint on what to do on the page that opens.
    @discardableResult
    func bindInBrowser(_ account: GitAccount) -> String {
        switch account.kind {
        case .github:
            guard ghState != .notInstalled else {
                return "Install gh first: run brew install gh in Terminal."
            }
            githubLogin.start()
            return "Opening the GitHub sign-in page…"
        case .gitlab:
            guard let key = GitActions.publicKey() else {
                return "This Mac has no SSH key. Create one in Terminal: ssh-keygen -t ed25519"
            }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(key, forType: .string)
            if let page = account.bindPage { NSWorkspace.shared.open(page) }
            return "This Mac's key is copied. Paste it on the page that opened, save and click “Check”."
        case .other:
            return "DevClean can't connect this server — add the key in its settings yourself."
        }
    }

    /// Check the environment once when the screen opens, not on every click:
    /// `gh auth status` goes to the network.
    func refreshGitEnvironment() {
        let model = self
        Task.detached(priority: .utility) {
            let state = GitActions.ghState()
            let identity = GitActions.identityConfigured()
            await MainActor.run {
                model.ghState = state
                model.gitIdentityConfigured = identity
            }
            // Servers are queried over the network, so after the quick checks and separately.
            let remotes = await MainActor.run { model.projectRemotes }
            let accounts = GitActions.detectAccounts(remotes: remotes, gh: state)
            await MainActor.run { model.gitAccounts = accounts }
        }
    }

    enum GitAction {
        case initialize
        case commitAll(String, push: Bool)
        case push
        case publish(account: GitAccount, name: String, isPrivate: Bool)
        case attach(String)
        case switchToSSHAndPush(String)

        var title: String {
            switch self {
            case .initialize: return "Create repository"
            case .commitAll(_, let push): return push ? "Commit and push to the server" : "Commit changes"
            case .push: return "Push to the server"
            case .publish(let account, _, _): return "Publish to \(account.title)"
            case .attach: return "Connect to address"
            case .switchToSSHAndPush: return "Switch to SSH and push"
            }
        }
    }

    func perform(_ action: GitAction, on project: DevProject) {
        guard gitBusyProject == nil else { return }
        gitBusyProject = project.id
        let model = self

        Task.detached(priority: .userInitiated) {
            let result: GitActions.ActionResult
            switch action {
            case .initialize:
                result = GitActions.initialize(project)
            case .commitAll(let message, let push):
                result = GitActions.commitAll(project, message: message, push: push)
            case .push:
                result = GitActions.push(project)
            case .publish(let account, let name, let isPrivate):
                result = GitActions.publish(project, to: account, name: name, isPrivate: isPrivate)
            case .attach(let address):
                result = GitActions.attach(project, remote: address)
            case .switchToSSHAndPush(let address):
                let sent = GitActions.switchRemoteAndPush(at: project.url, to: address)
                result = GitActions.ActionResult(success: sent.ok, log: sent.out + sent.err,
                                                 url: GitHosting.parse(address)?.webURL)
            }

            // Re-read the repository state so the screen is truthful right away.
            let refreshed = GitInspector.inspect(project.url)

            await MainActor.run {
                model.gitBusyProject = nil
                if let index = model.projects.firstIndex(where: { $0.id == project.id }) {
                    model.projects[index].git = refreshed
                }
                model.gitLog = GitActionLog(title: action.title,
                                            project: project.name,
                                            success: result.success,
                                            log: result.log.trimmingCharacters(in: .whitespacesAndNewlines),
                                            url: result.url,
                                            fallback: result.fallback,
                                            sshRemote: result.sshRemote,
                                            projectPath: project.url.path)
            }
        }
    }

    // MARK: - Folders

    func addRoot() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        panel.message = "Choose the folders where your projects live"
        guard panel.runModal() == .OK else { return }
        var updated = settings
        for url in panel.urls where !updated.rootPaths.contains(url.path) {
            updated.rootPaths.append(url.path)
        }
        settings = updated
    }

    func removeRoot(_ path: String) {
        var updated = settings
        updated.rootPaths.removeAll { $0 == path }
        settings = updated
    }
}
