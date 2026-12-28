import SwiftUI
import AppKit

/// `DevClean --snapshot=path.png --open=diskMap` — render the given section
/// to a file without opening a window. Needed for documentation screenshots and for
/// checking the interface without clicking through by hand.
@MainActor
enum SnapshotRunner {

    static func runIfRequested() {
        guard let argument = CommandLine.arguments.first(where: { $0.hasPrefix("--snapshot=") }) else { return }
        let path = String(argument.dropFirst("--snapshot=".count))
        let section = AppSection.requestedAtLaunch ?? .dashboard

        // `--dark` — capture the same screen in the dark theme without switching the system.
        // Both themes need to be viewed side by side: colors are defined in pairs and drift apart easily.
        // `--dark` / `--light` — capture the screen in the given theme without switching the system.
        // Both themes need to be viewed side by side: colors are defined in pairs and drift apart easily.
        let forced: NSAppearance? = CommandLine.arguments.contains("--dark")
            ? NSAppearance(named: .darkAqua)
            : (CommandLine.arguments.contains("--light") ? NSAppearance(named: .aqua) : nil)

        let model = AppModel()
        model.section = section
        prepare(model, for: section)

        // `--height=1600` — capture the whole screen when the content is taller than the window.
        // In snapshot mode scrolling unfolds into a stack, and at the regular 860
        // a long section gets cut off.
        let height = CommandLine.arguments
            .first { $0.hasPrefix("--height=") }
            .flatMap { Double(String($0.dropFirst("--height=".count))) } ?? 860

        // `--width=1000` — capture the screen at the width it is actually
        // kept at. At 1320 everything fits, and label wrapping, overlapping
        // columns and other cramping simply don't reproduce.
        let width = CommandLine.arguments
            .first { $0.hasPrefix("--width=") }
            .flatMap { Double(String($0.dropFirst("--width=".count))) } ?? 1320

        // `--menubar` — capture the menu bar panel instead of the window.
        let menubar = CommandLine.arguments.contains("--menubar")
        // `--sheet=publish` / `--sheet=commit` — capture an action sheet: it isn't drawn
        // over the screen, so we show it on its own.
        let sheet = CommandLine.arguments.first { $0.hasPrefix("--sheet=") }.map { String($0.dropFirst("--sheet=".count)) }
        let view = Group {
            if menubar {
                MenuBarPanel().fixedSize()
            } else if sheet == "publish", let project = model.projectsWithoutRemote.first ?? model.projects.first {
                PublishSheet(project: project).fixedSize()
            } else if sheet == "commit", let project = model.projectsDirty.first {
                CommitSheet(project: project).fixedSize()
            } else if sheet == "sshlog" {
                // The https refusal sheet offering to switch to SSH.
                GitLogSheet(log: GitActionLog(
                    title: "Pushing to the server", project: "notes-api", success: false,
                    log: (GitErrorHint.explain("fatal: Authentication failed") ?? "")
                        + "\n\nremote: HTTP Basic: Access denied.\nfatal: Authentication failed for 'https://gitlab.com/anna/notes-api.git/'",
                    url: nil, sshRemote: "git@gitlab.com:anna/notes-api.git"),
                            onSwitchToSSH: { _ in }).fixedSize()
            } else {
                RootView()
            }
        }
            .environmentObject(model)
            .environment(\.isSnapshotRendering, true)
            .environment(\.colorScheme, forced.map { $0.name == .darkAqua ? .dark : .light } ?? .light)
            .frame(width: menubar || sheet != nil ? nil : width, height: menubar || sheet != nil ? nil : height)

        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        // Without an explicit size proposal ScrollView collapses to zero,
        // and sections with lists render empty.
        renderer.proposedSize = menubar || sheet != nil ? .unspecified : ProposedViewSize(width: width, height: height)

        // The palette is built on dynamic NSColors: they look at the drawing
        // appearance, not at `NSApplication.appearance`. So we draw
        // inside the given appearance, otherwise `--dark` gives the same light picture.
        var rendered: CGImage?
        if let forced {
            forced.performAsCurrentDrawingAppearance { rendered = renderer.cgImage }
        } else {
            rendered = renderer.cgImage
        }

        guard let image = rendered else {
            FileHandle.standardError.write(Data("Couldn't render the interface\n".utf8))
            exit(1)
        }

        let bitmap = NSBitmapImageRep(cgImage: image)
        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            FileHandle.standardError.write(Data("Couldn't encode the PNG\n".utf8))
            exit(1)
        }
        do {
            try data.write(to: URL(fileURLWithPath: path))
            print("\(path) · \(image.width)x\(image.height)")
        } catch {
            FileHandle.standardError.write(Data("Couldn't write the file: \(error)\n".utf8))
            exit(1)
        }
        exit(0)
    }

    /// The data is prepared synchronously: the snapshot has to show a filled screen,
    /// not the "not scanned yet" state.
    private static func prepare(_ model: AppModel, for section: AppSection) {
        let settings = model.settings

        switch section {
        case .diskMap:
            let root = DiskMapService.makeRoot(URL(fileURLWithPath: NSHomeDirectory()))
            root.children = DiskMapService.loadChildren(of: root)
            root.size = (root.children ?? []).reduce(0) { $0 + $1.size }
            model.diskMapRoot = root
            model.diskMapCurrent = root

        case .bigFiles:
            model.bigFiles = BigFilesService.scan(roots: settings.roots,
                                                  minimumMegabytes: model.bigFilesMinimumMB) { _ in }

        case .apps:
            model.appsSnapshot = AppsService.scan { _ in }

        case .system:
            model.systemJunk = SystemJunkService.scan { _ in }

        case .caches:
            model.cacheGroups = SystemCacheScanner.scan { _ in }
            model.docker = DockerService.scan()

        case .simulators:
            model.simulators = SimulatorService.scan { _ in }

        case .dashboard, .projects, .findings, .git:
            model.projects = ProjectScanner.scan(roots: settings.roots,
                                                 maxDepth: settings.maxDepth,
                                                 excludedNames: Set(settings.excludedNames)) { _ in }
            model.cacheGroups = SystemCacheScanner.scan { _ in }
            model.docker = DockerService.scan()
            model.simulators = SimulatorService.scan { _ in }
            if section == .git || CommandLine.arguments.contains(where: { $0.hasPrefix("--sheet=") }) {
                model.ghState = GitActions.ghState()
                model.gitAccounts = GitActions.detectAccounts(remotes: model.projectRemotes, gh: model.ghState)
            }

        case .repo:
            // `--repo=path` — open a specific working copy without scanning.
            // Otherwise checking one screen costs a full walk of the work folders.
            if let argument = CommandLine.arguments.first(where: { $0.hasPrefix("--repo=") }) {
                let url = URL(fileURLWithPath: String(argument.dropFirst("--repo=".count)))
                model.repoModel.loadSynchronously(DevProject(url: url, name: url.lastPathComponent))
                // `--history` — capture the client's second tab.
                if CommandLine.arguments.contains("--history") {
                    model.repoModel.tab = .history
                }
                break
            }
            model.projects = ProjectScanner.scan(roots: settings.roots,
                                                 maxDepth: settings.maxDepth,
                                                 excludedNames: Set(settings.excludedNames)) { _ in }
            // For the snapshot we open the most "alive" repository: an empty
            // repository picker says nothing about the client.
            if let candidate = model.repositories.first(where: { $0.git.dirtyFiles > 0 })
                ?? model.repositories.first {
                model.repoModel.loadSynchronously(candidate)
            }

        case .settings:
            break

        case .activity:
            model.activity = ActivityLog.demo()
        }

        model.hasScannedOnce = true
        model.lastScan = Date()
        model.volume = VolumeInfo.current()
        for index in model.stages.indices {
            model.stages[index].state = .done
            model.stages[index].fraction = 1
        }

        // `--scanning` — capture the scan screen mid-run: stages in different
        // states, to check the mosaic layout at any width.
        if CommandLine.arguments.contains("--scanning") {
            model.isScanning = true
            let demo: [(ScanStage.State, Double, String, String)] = [
                (.running, 0.42, "~/Projects/ios-dev/university-app-admin/node_modules", ""),
                (.done, 1, "", "7 groups · 8.06 GB"),
                (.running, 0.7, "docker system df", ""),
                (.waiting, 0, "", ""),
            ]
            for (index, item) in demo.enumerated() where index < model.stages.count {
                model.stages[index].state = item.0
                model.stages[index].fraction = item.1
                model.stages[index].detail = item.2
                model.stages[index].summary = item.3
            }
        }
    }
}
