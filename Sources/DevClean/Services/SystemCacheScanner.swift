import Foundation

enum SystemCacheScanner {

    private struct Spec {
        let group: String
        let groupTitle: String
        let symbol: String
        let title: String
        let detail: String
        let relativePath: String       // relative to the home folder
        let risk: CacheRisk
        let childrenOnly: Bool
        let expand: Bool               // show subdirectories as separate rows
        let command: String?

        init(_ group: String, _ groupTitle: String, _ symbol: String,
             _ title: String, _ detail: String, _ relativePath: String,
             risk: CacheRisk = .safe, childrenOnly: Bool = true,
             expand: Bool = false, command: String? = nil) {
            self.group = group; self.groupTitle = groupTitle; self.symbol = symbol
            self.title = title; self.detail = detail; self.relativePath = relativePath
            self.risk = risk; self.childrenOnly = childrenOnly
            self.expand = expand; self.command = command
        }
    }

    private static let specs: [Spec] = [
        // Xcode
        Spec("xcode", "Xcode", "hammer.fill", "DerivedData",
             "Indexes and build products of all projects. Rebuilt on the next build.",
             "Library/Developer/Xcode/DerivedData", expand: true),
        Spec("xcode", "Xcode", "hammer.fill", "iOS DeviceSupport",
             "Firmware symbols of devices that were once connected. Needed only for debugging on that iOS version.",
             "Library/Developer/Xcode/iOS DeviceSupport", risk: .download, expand: true),
        Spec("xcode", "Xcode", "hammer.fill", "watchOS DeviceSupport",
             "Apple Watch firmware symbols.",
             "Library/Developer/Xcode/watchOS DeviceSupport", risk: .download, expand: true),
        Spec("xcode", "Xcode", "hammer.fill", "tvOS DeviceSupport",
             "Apple TV firmware symbols.",
             "Library/Developer/Xcode/tvOS DeviceSupport", risk: .download, expand: true),
        Spec("xcode", "Xcode", "hammer.fill", "Build archives",
             "xcarchive files from past releases. Needed if you plan to symbolicate crashes.",
             "Library/Developer/Xcode/Archives", risk: .careful, expand: true),
        Spec("xcode", "Xcode", "hammer.fill", "Xcode cache",
             "Internal cache of the Xcode app.",
             "Library/Caches/com.apple.dt.Xcode"),
        Spec("xcode", "Xcode", "hammer.fill", "CoreSimulator cache",
             "Temporary simulator files.",
             "Library/Developer/CoreSimulator/Caches"),
        Spec("xcode", "Xcode", "hammer.fill", "SwiftPM cache",
             "Downloaded Swift Package Manager packages.",
             "Library/Caches/org.swift.swiftpm", risk: .download),
        Spec("xcode", "Xcode", "hammer.fill", "Xcode logs",
             "Xcode build logs and crash reports.",
             "Library/Developer/Xcode/DocumentationCache"),

        // JavaScript
        Spec("js", "JavaScript", "hexagon.fill", "npm cache",
             "Archive of downloaded npm packages.",
             ".npm/_cacache", risk: .download, command: "npm cache clean --force"),
        Spec("js", "JavaScript", "hexagon.fill", "Yarn cache",
             "Archive of downloaded Yarn packages.",
             "Library/Caches/Yarn", risk: .download, command: "yarn cache clean"),
        Spec("js", "JavaScript", "hexagon.fill", "Yarn Berry cache",
             "Yarn 2+ cache.",
             ".yarn/berry/cache", risk: .download),
        Spec("js", "JavaScript", "hexagon.fill", "pnpm store",
             "Warning: the store is hard-linked to existing node_modules — cleaning it breaks dependencies that are already installed.",
             "Library/pnpm/store", risk: .careful, command: "pnpm store prune"),
        Spec("js", "JavaScript", "hexagon.fill", "Bun cache",
             "Bun package cache.",
             ".bun/install/cache", risk: .download),
        Spec("js", "JavaScript", "hexagon.fill", "Deno cache",
             "Downloaded Deno modules.",
             "Library/Caches/deno", risk: .download),
        Spec("js", "JavaScript", "hexagon.fill", "Playwright browsers",
             "Downloaded browsers for tests.",
             "Library/Caches/ms-playwright", risk: .download, command: "npx playwright install"),
        Spec("js", "JavaScript", "hexagon.fill", "Puppeteer browsers",
             "Downloaded Chromium builds.",
             ".cache/puppeteer", risk: .download),
        Spec("js", "JavaScript", "hexagon.fill", "Electron",
             "Downloaded Electron binaries.",
             "Library/Caches/electron", risk: .download),
        Spec("js", "JavaScript", "hexagon.fill", "electron-builder",
             "Electron builder cache.",
             "Library/Caches/electron-builder", risk: .download),
        Spec("js", "JavaScript", "hexagon.fill", "Cypress",
             "Downloaded Cypress binaries.",
             "Library/Caches/Cypress", risk: .download),

        // Python
        Spec("python", "Python", "chevron.left.forwardslash.chevron.right", "pip cache",
             "Downloaded package wheels.",
             "Library/Caches/pip", risk: .download, command: "pip cache purge"),
        Spec("python", "Python", "chevron.left.forwardslash.chevron.right", "uv cache",
             "Cache of the uv package manager.",
             ".cache/uv", risk: .download, command: "uv cache clean"),
        Spec("python", "Python", "chevron.left.forwardslash.chevron.right", "Poetry cache",
             "Poetry cache.",
             "Library/Caches/pypoetry", risk: .download),
        Spec("python", "Python", "chevron.left.forwardslash.chevron.right", "Conda pkgs",
             "Unpacked conda packages.",
             "miniconda3/pkgs", risk: .download, command: "conda clean --all"),
        Spec("python", "Python", "chevron.left.forwardslash.chevron.right", "Hugging Face",
             "Downloaded models and datasets. Can weigh tens of gigabytes.",
             ".cache/huggingface", risk: .download),

        // JVM / Android
        Spec("jvm", "JVM and Android", "cup.and.saucer.fill", "Gradle caches",
             "Gradle dependencies and artifacts.",
             ".gradle/caches", risk: .download),
        Spec("jvm", "JVM and Android", "cup.and.saucer.fill", "Gradle wrapper",
             "Downloaded Gradle distributions of various versions.",
             ".gradle/wrapper/dists", risk: .download, expand: true),
        Spec("jvm", "JVM and Android", "cup.and.saucer.fill", "Maven repository",
             "The local ~/.m2 repository.",
             ".m2/repository", risk: .download),
        Spec("jvm", "JVM and Android", "cup.and.saucer.fill", "Android system images",
             "System images for emulators. The largest part of the Android SDK.",
             "Library/Android/sdk/system-images", risk: .download, expand: true),
        Spec("jvm", "JVM and Android", "cup.and.saucer.fill", "Android build-cache",
             "Android Gradle Plugin build cache.",
             ".android/build-cache"),
        Spec("jvm", "JVM and Android", "cup.and.saucer.fill", "Android temp",
             "Temporary Android SDK files.",
             "Library/Android/sdk/.temp"),

        // Native languages
        Spec("native", "Go, Rust, C", "bolt.horizontal.fill", "Go module cache",
             "Downloaded Go modules.",
             "go/pkg/mod", risk: .download, command: "go clean -modcache"),
        Spec("native", "Go, Rust, C", "bolt.horizontal.fill", "Go build cache",
             "Go compilation cache.",
             "Library/Caches/go-build", command: "go clean -cache"),
        Spec("native", "Go, Rust, C", "bolt.horizontal.fill", "Cargo registry cache",
             "Downloaded crates.",
             ".cargo/registry/cache", risk: .download),
        Spec("native", "Go, Rust, C", "bolt.horizontal.fill", "Cargo registry src",
             "Unpacked crate sources.",
             ".cargo/registry/src", risk: .download),
        Spec("native", "Go, Rust, C", "bolt.horizontal.fill", "Cargo git checkouts",
             "Dependencies from git repositories.",
             ".cargo/git", risk: .download),
        Spec("native", "Go, Rust, C", "bolt.horizontal.fill", "ccache",
             "C/C++ compiler cache.",
             ".ccache", command: "ccache -C"),

        // Package managers
        Spec("pm", "Package managers", "shippingbox.fill", "CocoaPods cache",
             "Downloaded pods.",
             "Library/Caches/CocoaPods", risk: .download, command: "pod cache clean --all"),
        Spec("pm", "Package managers", "shippingbox.fill", "CocoaPods repos",
             "Clone of the pod specs (~1 GB, slow to download again).",
             ".cocoapods/repos", risk: .careful),
        Spec("pm", "Package managers", "shippingbox.fill", "Homebrew cache",
             "Downloaded bottles and formula archives.",
             "Library/Caches/Homebrew", risk: .download, command: "brew cleanup -s"),
        Spec("pm", "Package managers", "shippingbox.fill", "RubyGems cache",
             "Downloaded gems.",
             ".gem/cache", risk: .download),
        Spec("pm", "Package managers", "shippingbox.fill", "Bundler cache",
             "Bundler cache.",
             ".bundle/cache", risk: .download),
        Spec("pm", "Package managers", "shippingbox.fill", "pub cache (Dart)",
             "Downloaded Dart and Flutter packages.",
             ".pub-cache", risk: .download),
        Spec("pm", "Package managers", "shippingbox.fill", "NuGet",
             ".NET package cache.",
             ".nuget/packages", risk: .download, command: "dotnet nuget locals all --clear"),

        // Editors
        Spec("editors", "Editors and IDEs", "macwindow", "JetBrains caches",
             "JetBrains IDE indexes. Rebuilt when a project is opened.",
             "Library/Caches/JetBrains", expand: true),
        Spec("editors", "Editors and IDEs", "macwindow", "VS Code — Cache",
             "Cache of the editor's network resources.",
             "Library/Application Support/Code/Cache"),
        Spec("editors", "Editors and IDEs", "macwindow", "VS Code — CachedData",
             "Compiled extension code.",
             "Library/Application Support/Code/CachedData"),
        Spec("editors", "Editors and IDEs", "macwindow", "VS Code — workspaceStorage",
             "State of old workspaces, often from deleted projects.",
             "Library/Application Support/Code/User/workspaceStorage", risk: .careful),
        Spec("editors", "Editors and IDEs", "macwindow", "Cursor — CachedData",
             "Cursor editor cache.",
             "Library/Application Support/Cursor/CachedData")
    ]

    static func scan(progress: @escaping (ScanProgress) -> Void) -> [CacheGroup] {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        let fm = FileManager.default

        // Keep only the paths that exist
        let present = specs.compactMap { spec -> (Spec, URL)? in
            let url = home.appendingPathComponent(spec.relativePath)
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { return nil }
            return (spec, url)
        }
        guard !present.isEmpty else { return [] }

        progress(ScanProgress(phase: "Tool caches", detail: "measuring sizes", fraction: 0.2))

        // Expandable directories are measured in one walk together with their children,
        // the rest — in a batch. Otherwise DerivedData would be walked twice.
        let expandable = present.filter(\.0.expand)
        let plain = present.filter { !$0.0.expand }

        let plainSizes = DiskSizer.sizes(of: plain.map(\.1))
        var expandedTotals: [String: Int64] = [:]
        var expandedChildren: [String: [(url: URL, size: Int64)]] = [:]
        if !expandable.isEmpty {
            let lock = NSLock()
            DispatchQueue.concurrentPerform(iterations: expandable.count) { index in
                let url = expandable[index].1
                let result = DiskSizer.expandedSizes(of: url)
                lock.lock()
                expandedTotals[url.path] = result.total
                expandedChildren[url.path] = result.children
                lock.unlock()
            }
        }
        let sizes = plainSizes.merging(expandedTotals) { _, new in new }

        progress(ScanProgress(phase: "Tool caches", detail: "building the list", fraction: 0.85))
        var items: [(Spec, CacheItem)] = []
        for pair in present {
            let (spec, url) = pair
            var item = CacheItem(
                title: spec.title,
                detail: spec.detail,
                path: url,
                size: sizes[url.path] ?? 0,
                risk: spec.risk,
                childrenOnly: spec.childrenOnly,
                deletable: spec.risk != .careful || spec.childrenOnly,
                command: spec.command
            )
            if spec.expand && item.size > 200 * 1024 * 1024 {
                item.children = (expandedChildren[url.path] ?? []).prefix(40).map { child in
                    CacheItem(title: child.url.lastPathComponent,
                              detail: "",
                              path: child.url,
                              size: child.size,
                              risk: spec.risk,
                              childrenOnly: false,
                              deletable: item.deletable,
                              command: nil)
                }
            }
            items.append((spec, item))
        }

        // Group in the original order of appearance
        var order: [String] = []
        var grouped: [String: (title: String, symbol: String, items: [CacheItem])] = [:]
        for (spec, item) in items {
            if grouped[spec.group] == nil {
                grouped[spec.group] = (spec.groupTitle, spec.symbol, [])
                order.append(spec.group)
            }
            grouped[spec.group]?.items.append(item)
        }

        progress(ScanProgress(phase: "Tool caches", detail: "", fraction: 1))
        return order.compactMap { key in
            guard let g = grouped[key] else { return nil }
            return CacheGroup(id: key, title: g.title, symbol: g.symbol,
                              items: g.items.sorted { $0.size > $1.size })
        }
    }
}
