import Foundation

/// `DevClean --scan` — the same logic as in the app, only as text.
/// Handy to call from the terminal without keeping a window open.
enum HeadlessReport {

    static func runIfRequested() {
        let args = CommandLine.arguments
        if args.contains("--profile") { runProfile(); exit(0) }
        if args.contains("--system") { runSystemReport(verbose: args.contains("--verbose")); exit(0) }
        guard args.contains("--scan") || args.contains("--report") else { return }

        let settings = AppSettings.load()
        let verbose = args.contains("--verbose")

        print("DevClean · report for \(plural(settings.rootPaths.count, "work folder", "work folders"))")
        for path in settings.rootPaths {
            print("   \(path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))")
        }
        print("")

        let projects = ProjectScanner.scan(roots: settings.roots,
                                           maxDepth: settings.maxDepth,
                                           excludedNames: Set(settings.excludedNames)) { progress in
            if verbose, let data = "  \(progress.phase): \(progress.detail)\n".data(using: .utf8) {
                FileHandle.standardError.write(data)
            }
        }

        let junkTotal = projects.reduce(0) { $0 + $1.junkSize }
        print("Projects: \(projects.count) · junk: \(junkTotal.formattedBytes)\n")

        let whole = projects.reduce(Int64(0)) { $0 + $1.totalSize }
        print("Layers (\(whole.formattedBytes) total):")
        for layer in ProjectLayer.allCases {
            let size = projects.reduce(Int64(0)) { $0 + $1.size(of: layer) }
            guard size > 0 else { continue }
            let share = whole > 0 ? Int((Double(size) / Double(whole) * 100).rounded()) : 0
            print("  \(layer.title.padding(toLength: 22, withPad: " ", startingAt: 0)) \(size.formattedBytes.padding(toLength: 11, withPad: " ", startingAt: 0)) \(share)%")
        }
        let unknown = projects.flatMap { project in
            project.unknownByTop.map { (name: project.name + "/" + $0.key, size: $0.value) }
        }.sorted { $0.size > $1.size }
        if !unknown.isEmpty {
            print("Where most of the unrecognized data is:")
            for item in unknown.prefix(25) {
                print("  \(item.size.formattedBytes.padding(toLength: 11, withPad: " ", startingAt: 0)) \(item.name)")
            }
        }
        print("")

        print("Top by cleanup gain:")
        for project in projects.prefix(15) where project.junkSize > 0 {
            let name = project.name.padding(toLength: min(30, max(project.name.count, 30)), withPad: " ", startingAt: 0)
            let size = project.junkSize.formattedBytes
            let total = project.totalSize.formattedBytes.padding(toLength: 10, withPad: " ", startingAt: 0)
            print("  \(name)  junk \(size.padding(toLength: 10, withPad: " ", startingAt: 0)) of \(total)  \(project.activity.title.padding(toLength: 12, withPad: " ", startingAt: 0))  \(project.displayPath)")
        }

        var mutable = projects
        ProjectScanner.markDuplicates(&mutable)
        let archives = mutable.filter(\.looksLikeDownloadedArchive)
        if !archives.isEmpty {
            let size = archives.reduce(0) { $0 + $1.totalSize }
            print("\nUnpacked GitHub archives (no git): \(archives.count), \(size.formattedBytes)")
            for project in archives.prefix(10) {
                print("  \(project.displayPath) — \(project.totalSize.formattedBytes)")
            }
        }
        let duplicates = Dictionary(grouping: mutable.filter(\.isDuplicate)) { $0.duplicateKey ?? "" }
        if !duplicates.isEmpty {
            print("\nCopies of the same project: \(duplicates.count)")
            for (key, group) in duplicates.prefix(10) {
                print("  \(key)")
                for project in group.sorted(by: { $0.lastActivity > $1.lastActivity }) {
                    print("     \(project.displayPath) — \(project.totalSize.formattedBytes), \(project.lastActivity.relativeText)")
                }
            }
        }

        let noGit = projects.filter { !$0.git.isRepo }
        let noRemote = projects.filter { $0.git.isRepo && !$0.git.hasRemote && !$0.git.isEmptyRepo }
        let dirty = projects.filter { $0.git.dirtyFiles > 0 }
        print("\nGit: no repository \(noGit.count) · no remote \(noRemote.count) · with changes \(dirty.count)")
        for project in noGit.prefix(10) { print("  no git: \(project.displayPath)") }
        for project in noRemote.prefix(10) { print("  no remote: \(project.displayPath)") }

        let caches = SystemCacheScanner.scan { _ in }
        print("\nTool caches:")
        for group in caches {
            print("  \(group.title): \(group.size.formattedBytes)")
            if verbose {
                for item in group.items where item.size > 0 {
                    print("     \(item.title) — \(item.size.formattedBytes)")
                }
            }
        }

        let docker = DockerService.scan()
        switch docker.state {
        case .notInstalled:
            print("\nDocker: not installed")
        case .notRunning:
            print("\nDocker: daemon not running, \(docker.diskImageSize.formattedBytes) on disk")
        case .ready:
            print("\nDocker: \(docker.diskImageSize.formattedBytes) on disk," +
                  " \(docker.totalUsage.formattedBytes) used inside," +
                  " \(docker.reclaimable.formattedBytes) can be reclaimed")
            for row in docker.rows {
                print("  \(row.title): \(row.size.formattedBytes) (\(row.reclaimable.formattedBytes) reclaimable)")
            }
        }

        let sims = SimulatorService.scan { _ in }
        let unavailableSize = sims.unavailable.reduce(0) { $0 + $1.size }
        print("\nSimulators: \(sims.devices.count) · \(sims.totalDeviceSize.formattedBytes)" +
              " · unavailable: \(sims.unavailable.count), \(unavailableSize.formattedBytes)")
        if !sims.androidEmulators.isEmpty {
            print("Android AVD: \(sims.androidEmulators.count) · \(sims.androidSize.formattedBytes)")
        }

        let volume = VolumeInfo.current()
        print("\nDisk \"\(volume.name)\": \(volume.used.formattedBytes) of \(volume.total.formattedBytes) used" +
              " (\(Int(volume.usedFraction * 100))%), \(volume.free.formattedBytes) free")

        exit(0)
    }

    /// `DevClean --system` — sections in the spirit of CleanMyMac: large files,
    /// apps with leftovers, system junk and the Trash.
    static func runSystemReport(verbose: Bool) {
        let settings = AppSettings.load()

        let files = BigFilesService.scan(roots: settings.roots, minimumMegabytes: 100) { _ in }
        print("Files over 100 MB: \(files.count), \(files.reduce(0) { $0 + $1.size }.formattedBytes)")
        for file in files.prefix(12) {
            print("  \(file.size.formattedBytes.padding(toLength: 10, withPad: " ", startingAt: 0)) \(file.category.title.padding(toLength: 20, withPad: " ", startingAt: 0)) \(file.displayPath)")
        }

        let apps = AppsService.scan { _ in }
        print("\nApps: \(apps.apps.count), \(apps.totalSize.formattedBytes)")
        for app in apps.apps.prefix(8) {
            let used = app.lastUsed.map { "opened \($0.relativeText)" } ?? "no data"
            print("  \(app.size.formattedBytes.padding(toLength: 10, withPad: " ", startingAt: 0)) \(app.name) — \(used), leftovers: \(app.leftoversSize.formattedBytes)")
        }
        print("Leftovers from deleted apps: \(apps.orphans.count), \(apps.orphansSize.formattedBytes)")
        for orphan in apps.orphans.prefix(10) {
            print("  \(orphan.bundleID) — \(orphan.size.formattedBytes)")
        }

        let junk = SystemJunkService.scan { _ in }
        print("\nSystem junk: \(junk.total.formattedBytes)")
        for group in junk.groups {
            print("  \(group.title): \(group.size.formattedBytes)")
            if verbose {
                for item in group.items.prefix(8) where item.size > 0 {
                    print("     \(item.title) — \(item.size.formattedBytes)")
                }
            }
        }
        for trash in junk.trashes {
            print("  Trash (\(trash.volume)): \(trash.size.formattedBytes), \(plural(trash.itemCount, "item", "items"))")
        }
    }

    /// `DevClean --profile` — what each stage costs and how long
    /// the whole pass takes when the stages run in parallel.
    static func runProfile() {
        let settings = AppSettings.load()
        let roots = settings.roots
        let depth = settings.maxDepth
        let excluded = Set(settings.excludedNames)

        func measure<T>(_ title: String, _ work: () -> T) -> (T, TimeInterval) {
            let start = Date()
            let value = work()
            let elapsed = Date().timeIntervalSince(start)
            print(String(format: "  %-30@ %6.2f s", title as NSString, elapsed))
            return (value, elapsed)
        }

        print("Scan profile\n")
        print("By stage (size cache cleared):")
        SizeCache.shared.removeAll()

        let (projects, tProjects) = measure("Projects and dependencies") {
            ProjectScanner.scan(roots: roots, maxDepth: depth, excludedNames: excluded) { _ in }
        }
        SizeCache.shared.removeAll()
        let (caches, tCaches) = measure("Tool caches") { SystemCacheScanner.scan { _ in } }
        let (_, tDocker) = measure("Docker") { DockerService.scan() }
        SizeCache.shared.removeAll()
        let (sims, tSims) = measure("Simulators") { SimulatorService.scan { _ in } }

        let sequential = tProjects + tCaches + tDocker + tSims
        print(String(format: "  %-30@ %6.2f s", "sum (as before)" as NSString, sequential))

        print("\nIn parallel (cache cleared):")
        SizeCache.shared.removeAll()
        let start = Date()
        let group = DispatchGroup()
        for work in [
            { _ = ProjectScanner.scan(roots: roots, maxDepth: depth, excludedNames: excluded) { _ in } },
            { _ = SystemCacheScanner.scan { _ in } },
            { _ = DockerService.scan() },
            { _ = SimulatorService.scan { _ in } }
        ] as [() -> Void] {
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async { work(); group.leave() }
        }
        group.wait()
        let concurrent = Date().timeIntervalSince(start)
        print(String(format: "  %-30@ %6.2f s", "full pass" as NSString, concurrent))

        print("\nSame, but through withTaskGroup (as in the app):")
        SizeCache.shared.removeAll()
        let taskGroupStart = Date()
        let semaphore = DispatchSemaphore(value: 0)
        Task.detached(priority: .userInitiated) {
            await withTaskGroup(of: Void.self) { group in
                group.addTask { _ = ProjectScanner.scan(roots: roots, maxDepth: depth, excludedNames: excluded) { _ in } }
                group.addTask { _ = SystemCacheScanner.scan { _ in } }
                group.addTask { _ = DockerService.scan() }
                group.addTask { _ = SimulatorService.scan { _ in } }
            }
            semaphore.signal()
        }
        semaphore.wait()
        print(String(format: "  %-30@ %6.2f s", "full pass" as NSString, Date().timeIntervalSince(taskGroupStart)))

        print("\nSections computed when opened:")
        SizeCache.shared.removeAll()
        var appsFirstPaint: TimeInterval = 0
        _ = measure("Apps — full scan") { () -> Int in
            let start = Date()
            let snapshot = AppsService.scan { _ in } onApps: { _ in
                if appsFirstPaint == 0 { appsFirstPaint = Date().timeIntervalSince(start) }
            }
            return snapshot.apps.count
        }
        print(String(format: "  %-30@ %6.2f s", "  of which before the list" as NSString, appsFirstPaint))
        SizeCache.shared.removeAll()
        _ = measure("System junk") { SystemJunkService.scan { _ in } }
        SizeCache.shared.removeAll()
        var filesFirstPaint: TimeInterval = 0
        _ = measure("Large files — full scan") { () -> Int in
            let start = Date()
            return BigFilesService.scan(roots: roots, minimumMegabytes: 100) { _ in } onPartial: { _ in
                if filesFirstPaint == 0 { filesFirstPaint = Date().timeIntervalSince(start) }
            }.count
        }
        print(String(format: "  %-30@ %6.2f s", "  of which before first rows" as NSString, filesFirstPaint))
        SizeCache.shared.removeAll()
        _ = measure("Disk map — first time") {
            let root = DiskMapService.makeRoot(URL(fileURLWithPath: NSHomeDirectory()))
            return DiskMapService.loadChildren(of: root).count
        }
        _ = measure("Disk map — again") {
            let root = DiskMapService.makeRoot(URL(fileURLWithPath: NSHomeDirectory()))
            return DiskMapService.loadChildren(of: root).count
        }
        var firstTile: TimeInterval = 0
        _ = measure("Disk map — first tile") { () -> Int in
            SizeCache.shared.removeAll()
            let root = DiskMapService.makeRoot(URL(fileURLWithPath: NSHomeDirectory()))
            let start = Date()
            var captured = false
            _ = DiskMapService.loadChildren(of: root) { ready, done, _ in
                if !captured && done > 0 && !ready.isEmpty {
                    firstTile = Date().timeIntervalSince(start)
                    captured = true
                }
            }
            return 0
        }
        print(String(format: "  %-30@ %6.2f s", "  of which before first tile" as NSString, firstTile))

        print("\nRepeat pass (cache warm):")
        let warm = Date()
        let g2 = DispatchGroup()
        for work in [
            { _ = ProjectScanner.scan(roots: roots, maxDepth: depth, excludedNames: excluded) { _ in } },
            { _ = SystemCacheScanner.scan { _ in } },
            { _ = DockerService.scan() },
            { _ = SimulatorService.scan { _ in } }
        ] as [() -> Void] {
            g2.enter()
            DispatchQueue.global(qos: .userInitiated).async { work(); g2.leave() }
        }
        g2.wait()
        print(String(format: "  %-30@ %6.2f s", "full pass" as NSString, Date().timeIntervalSince(warm)))

        print("\nFound: \(plural(projects.count, "project", "projects")), \(plural(caches.count, "cache group", "cache groups")), \(plural(sims.devices.count, "simulator", "simulators"))")
    }
}
