import Foundation

struct ScanProgress {
    var phase: String = ""
    var detail: String = ""
    var fraction: Double = 0
}

enum ProjectScanner {

    // MARK: Finding project roots

    /// We descend from the root folders until we hit a project marker.
    /// A found project is not expanded further — otherwise a monorepo would yield hundreds of "projects".
    /// The path as it is written on disk: with the real letter case.
    /// A folder that does not exist is not affected — it is returned as it was.
    static func canonical(_ url: URL) -> URL {
        let standard = url.standardizedFileURL
        guard let path = (try? standard.resourceValues(forKeys: [.canonicalPathKey]))?.canonicalPath else {
            return standard
        }
        return URL(fileURLWithPath: path)
    }

    static func discover(roots: [URL], maxDepth: Int, excludedNames: Set<String>) -> [URL] {
        let fm = FileManager.default
        var found: [URL] = []
        var seen: Set<String> = []
        var queue: [(url: URL, depth: Int)] = roots.map { (canonical($0), 0) }

        while !queue.isEmpty {
            let (dir, depth) = queue.removeFirst()
            guard depth <= maxDepth else { continue }
            guard !seen.contains(dir.path) else { continue }
            seen.insert(dir.path)

            guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { continue }
            let nameSet = Set(names)

            let isProject = !ProjectMarkers.inspect(contents: names).ecosystems.isEmpty
                || nameSet.contains(".git")

            if isProject {
                found.append(dir)
                continue
            }

            for name in names {
                if name.hasPrefix(".") { continue }
                if excludedNames.contains(name) { continue }
                if JunkRules.neverDescend.contains(name) { continue }
                let child = dir.appendingPathComponent(name)
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: child.path, isDirectory: &isDir), isDir.boolValue else { continue }
                // symlinks are not followed — otherwise it is easy to end up in a loop
                if let values = try? child.resourceValues(forKeys: [.isSymbolicLinkKey]),
                   values.isSymbolicLink == true { continue }
                queue.append((child, depth + 1))
            }
        }
        return found
    }

    // MARK: Analyzing a single project

    static func analyze(_ root: URL) -> DevProject {
        let fm = FileManager.default
        let rootNames = (try? fm.contentsOfDirectory(atPath: root.path)) ?? []
        let inspected = ProjectMarkers.inspect(contents: rootNames)

        var project = DevProject(url: root, name: root.lastPathComponent)
        project.ecosystems = inspected.ecosystems.isEmpty ? [.other] : inspected.ecosystems

        var junk: [JunkEntry] = []
        var newestSource = Date.distantPast
        var sourceFiles = 0
        var sourceBytes: Int64 = 0
        var unmeasured: [PendingMeasure] = []
        var layers: [ProjectLayer: Int64] = [:]
        var unknownByTop: [String: Int64] = [:]

        // Walk the project tree without entering the junk that was found.
        // `forced` — the layer set by a folder above (.idea, .xcassets);
        // `top` — the top-level folder, to explain where the unrecognized content lives.
        var stack: [(url: URL, depth: Int, forced: ProjectLayer?, top: String?)] = [(root, 0, nil, nil)]
        let maxInnerDepth = 8

        while let (dir, depth, forced, top) = stack.popLast() {
            guard let entries = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey],
                options: []
            ) else { continue }

            for entry in entries {
                let name = entry.lastPathComponent
                let values = try? entry.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey,
                                                                 .contentModificationDateKey,
                                                                 .totalFileAllocatedSizeKey,
                                                                 .fileAllocatedSizeKey])
                if values?.isSymbolicLink == true { continue }

                if values?.isDirectory == true {
                    if name == ".git" {
                        // The root .git is measured separately, nested ones (submodules) — here.
                        if depth > 0 { unmeasured.append(PendingMeasure(url: entry, layer: .history, top: top ?? name)) }
                        continue
                    }
                    if let rule = JunkRules.match(dirName: name, markers: inspected.markers) {
                        junk.append(JunkEntry(path: entry,
                                              ruleName: rule.dirName,
                                              ecosystem: rule.ecosystem,
                                              confidence: rule.confidence,
                                              restoreHint: rule.restoreHint,
                                              layer: rule.layer))
                        continue   // we do not descend into junk
                    }
                    // The directory is skipped — but its weight is still part of the project.
                    let inherited = LayerRules.layer(forDirectory: name) ?? forced
                    if JunkRules.neverDescend.contains(name) {
                        unmeasured.append(PendingMeasure(url: entry, layer: inherited ?? .unknown, top: top ?? name))
                        continue
                    }
                    if depth < maxInnerDepth {
                        stack.append((entry, depth + 1, inherited, top ?? name))
                    } else {
                        unmeasured.append(PendingMeasure(url: entry, layer: inherited ?? .unknown, top: top ?? name))
                    }
                } else {
                    sourceFiles += 1
                    // The source size is accumulated right here: the files are already
                    // being enumerated anyway, and a separate du pass over the project root
                    // would walk all of node_modules again.
                    let bytes = Int64(values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? 0)
                    sourceBytes += bytes
                    let layer = forced ?? LayerRules.layer(forFile: name)
                    if layer == .unknown {
                        unknownByTop[top ?? ".", default: 0] += bytes
                    } else {
                        layers[layer, default: 0] += bytes
                    }
                    if sourceFiles < 40_000, let m = values?.contentModificationDate, m > newestSource {
                        newestSource = m
                    }
                }
            }
        }

        project.junk = junk
        project.lastSourceChange = newestSource
        project.sourceFileCount = sourceFiles
        project.totalSize = sourceBytes   // junk, .git and skipped items are added after the measurements
        project.unmeasuredPaths = unmeasured
        project.measuredLayers = layers
        project.unknownByTop = unknownByTop
        return project
    }

    // MARK: Full pass

    static func scan(roots: [URL],
                     maxDepth: Int,
                     excludedNames: Set<String>,
                     progress: @escaping (ScanProgress) -> Void) -> [DevProject] {

        progress(ScanProgress(phase: "Looking for projects", detail: "walking work folders", fraction: 0.02))
        let candidates = discover(roots: roots, maxDepth: maxDepth, excludedNames: excludedNames)
        guard !candidates.isEmpty else { return [] }

        // 1. Project structure + junk search (in parallel)
        var projects = [DevProject?](repeating: nil, count: candidates.count)
        let lock = NSLock()
        let counter = Counter()

        DispatchQueue.concurrentPerform(iterations: candidates.count) { index in
            let project = analyze(candidates[index])
            lock.lock(); projects[index] = project; lock.unlock()
            let done = counter.increment()
            if done % 3 == 0 || done == candidates.count {
                progress(ScanProgress(
                    phase: "Analyzing projects",
                    detail: "\(done) of \(candidates.count) · \(project.name)",
                    fraction: 0.05 + 0.45 * Double(done) / Double(candidates.count)))
            }
        }
        var result = projects.compactMap { $0 }

        // 2. Git state (in parallel, but gently — git is heavy on the disk)
        let gitCounter = Counter()
        let gitInfos = UnsafeBox([GitInfo?](repeating: nil, count: result.count))
        DispatchQueue.concurrentPerform(iterations: result.count) { index in
            let info = GitInspector.inspect(result[index].url)
            lock.lock(); gitInfos.value[index] = info; lock.unlock()
            let done = gitCounter.increment()
            if done % 5 == 0 || done == result.count {
                progress(ScanProgress(
                    phase: "Checking git",
                    detail: "\(done) of \(result.count)",
                    fraction: 0.5 + 0.2 * Double(done) / Double(result.count)))
            }
        }
        for index in result.indices {
            result[index].git = gitInfos.value[index] ?? GitInfo()
        }

        // 3. We measure only what was not counted during the walk: junk directories and .git.
        //    The walk did not enter them, but du handles them in a single pass.
        progress(ScanProgress(phase: "Measuring sizes",
                              detail: "dependencies and builds",
                              fraction: 0.75))
        let fm = FileManager.default
        let junkURLs = result.flatMap { $0.junk.map(\.path) }
        let gitURLs = result.map { $0.url.appendingPathComponent(".git") }
            .filter { fm.fileExists(atPath: $0.path) }
        let skippedURLs = result.flatMap(\.unmeasuredPaths).map(\.url)
        let measured = DiskSizer.sizes(of: junkURLs + gitURLs + skippedURLs)

        for index in result.indices {
            for j in result[index].junk.indices {
                result[index].junk[j].size = measured[result[index].junk[j].path.path] ?? 0
            }
            let gitPath = result[index].url.appendingPathComponent(".git").path
            var skipped: Int64 = 0
            for pending in result[index].unmeasuredPaths {
                let size = measured[pending.url.path] ?? 0
                skipped += size
                if pending.layer == .unknown {
                    result[index].unknownByTop[pending.top, default: 0] += size
                } else {
                    result[index].measuredLayers[pending.layer, default: 0] += size
                }
            }
            result[index].measuredLayers[.history, default: 0] += measured[gitPath] ?? 0
            result[index].totalSize += result[index].junkSize + (measured[gitPath] ?? 0) + skipped
            result[index].unmeasuredPaths = []
        }

        markDuplicates(&result)

        progress(ScanProgress(phase: "Done", detail: "", fraction: 1))
        return result.sorted { $0.cleanScore > $1.cleanScore }
    }

    /// Projects count as copies if the remote address OR the normalized name matches.
    /// Links are merged: a clone with a remote and its copy without git end up in one group,
    /// even though they share no key. Identical `frontend` folders from different monorepos do not count.
    static func markDuplicates(_ projects: inout [DevProject]) {
        guard projects.count > 1 else { return }

        var parent = Array(projects.indices)
        func find(_ index: Int) -> Int {
            var root = index
            while parent[root] != root {
                parent[root] = parent[parent[root]]
                root = parent[root]
            }
            return root
        }
        func union(_ lhs: Int, _ rhs: Int) {
            let a = find(lhs), b = find(rhs)
            if a != b { parent[b] = a }
        }

        var firstWithName: [String: Int] = [:]
        var firstWithRemote: [String: Int] = [:]

        for (index, project) in projects.enumerated() {
            let name = ProjectNaming.normalized(project.name)
            if !name.isEmpty && !ProjectNaming.genericNames.contains(name) {
                if let existing = firstWithName[name] { union(existing, index) }
                else { firstWithName[name] = index }
            }
            if let remote = project.git.remoteURL, !remote.isEmpty {
                let key = ProjectNaming.normalizedRemote(remote)
                if let existing = firstWithRemote[key] { union(existing, index) }
                else { firstWithRemote[key] = index }
            }
        }

        var members: [Int: [Int]] = [:]
        for index in projects.indices { members[find(index), default: []].append(index) }

        for (root, group) in members where group.count > 1 {
            let remotes = Set(group.compactMap { projects[$0].git.remoteURL }
                .map(ProjectNaming.normalizedRemote))
            let key: String
            if remotes.count == 1, let remote = remotes.first {
                key = "remote:" + remote
            } else {
                key = "name:" + ProjectNaming.normalized(projects[root].name)
            }
            for index in group { projects[index].duplicateKey = key }
        }
    }
}

// MARK: - Small thread-safe helpers

final class Counter: @unchecked Sendable {
    private var value = 0
    private let lock = NSLock()
    func increment() -> Int {
        lock.lock(); defer { lock.unlock() }
        value += 1
        return value
    }
}

final class UnsafeBox<T>: @unchecked Sendable {
    var value: T
    init(_ value: T) { self.value = value }
}
