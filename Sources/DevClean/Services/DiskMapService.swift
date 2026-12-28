import Foundation

/// Disk map node. Children load lazily: building the whole tree
/// for the home folder makes no sense, while on click it is instant.
final class DiskNode: Identifiable, Hashable {
    let id = UUID()
    let url: URL
    let name: String
    var size: Int64
    let isDirectory: Bool
    let category: DiskCategory
    var children: [DiskNode]?
    weak var parent: DiskNode?

    init(url: URL, size: Int64, isDirectory: Bool, parent: DiskNode? = nil,
         markers: Set<String> = []) {
        self.url = url
        self.name = url.lastPathComponent
        self.size = size
        self.isDirectory = isDirectory
        self.parent = parent
        self.category = isDirectory
            ? DiskCategory.forDirectory(url.lastPathComponent, markers: markers)
            : DiskCategory.forFile(url.lastPathComponent)
    }

    var isLoaded: Bool { children != nil }

    /// Path from the map root to this node — for breadcrumbs.
    var breadcrumbs: [DiskNode] {
        var chain: [DiskNode] = []
        var current: DiskNode? = self
        while let node = current {
            chain.insert(node, at: 0)
            current = node.parent
        }
        return chain
    }

    static func == (lhs: DiskNode, rhs: DiskNode) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

enum DiskCategory: String, CaseIterable {
    case junk           // dependencies and builds
    case code
    case media
    case archive
    case diskImage
    case database
    case binary
    case model
    case document
    case system
    case folder
    case other

    var title: String {
        switch self {
        case .junk: return "Dependencies"
        case .code: return "Code"
        case .media: return "Media"
        case .archive: return "Archives"
        case .diskImage: return "Disk images"
        case .database: return "Databases and dumps"
        case .binary: return "Binaries and builds"
        case .model: return "ML models"
        case .document: return "Documents"
        case .system: return "System"
        case .folder: return "Folders"
        case .other: return "Other"
        }
    }

    /// Markers are file names in the same folder. Without them `Library`, `target`
    /// and `build` cannot be treated as junk: `~/Library` is not a Unity project.
    static func forDirectory(_ name: String, markers: Set<String> = []) -> DiskCategory {
        if JunkRules.match(dirName: name, markers: markers) != nil { return .junk }
        if name.hasPrefix(".") || name == "Library" || name == "System" { return .system }
        return .folder
    }

    static func forFile(_ name: String) -> DiskCategory {
        let ext = (name as NSString).pathExtension.lowercased()
        switch ext {
        case "mp4", "mov", "avi", "mkv", "mp3", "wav", "aiff", "png", "jpg", "jpeg", "heic", "gif", "psd", "sketch", "fig":
            return .media
        case "zip", "tar", "gz", "bz2", "xz", "7z", "rar", "tgz", "ipa", "xcarchive", "jar", "aar":
            return .archive
        case "dmg", "iso", "pkg", "img", "qcow2", "vmdk", "raw", "sparsebundle", "sparseimage":
            return .diskImage
        case "sql", "dump", "sqlite", "sqlite3", "db", "bak", "csv", "parquet", "bson":
            return .database
        case "so", "dylib", "a", "o", "apk", "aab", "wasm", "node", "exe", "bin", "lib", "framework", "pdb":
            return .binary
        case "gguf", "safetensors", "ckpt", "pt", "pth", "onnx", "mlmodel", "mlpackage", "h5", "pb", "tflite":
            return .model
        case "swift", "js", "ts", "tsx", "jsx", "py", "rb", "go", "rs", "java", "kt", "c", "cpp", "h", "m", "php", "cs":
            return .code
        case "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "key", "txt", "md":
            return .document
        default:
            return .other
        }
    }
}

enum DiskMapService {

    /// Direct children of a node. Each subdirectory is measured by its own `du` — this spreads
    /// the work across cores, and the result arrives in parts: no need to stare
    /// at an empty screen while `~/Library` is being measured.
    static func loadChildren(of node: DiskNode,
                             onPartial: ((_ ready: [DiskNode], _ done: Int, _ total: Int) -> Void)? = nil) -> [DiskNode] {
        guard node.isDirectory else { return [] }
        let fm = FileManager.default

        var files: [DiskNode] = []
        var directories: [URL] = []
        let markers = Set((try? fm.contentsOfDirectory(atPath: node.url.path)) ?? [])

        if let entries = try? fm.contentsOfDirectory(
            at: node.url,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey,
                                         .totalFileAllocatedSizeKey, .fileAllocatedSizeKey],
            options: []) {
            for entry in entries {
                let values = try? entry.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey,
                                                                 .totalFileAllocatedSizeKey, .fileAllocatedSizeKey])
                if values?.isSymbolicLink == true { continue }
                if values?.isDirectory == true {
                    directories.append(entry)
                } else {
                    let size = Int64(values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? 0)
                    guard size > 0 else { continue }
                    files.append(DiskNode(url: entry, size: size, isDirectory: false, parent: node))
                }
            }
        }

        // Files are known right away — we show them without waiting for the directories.
        var result = files.sorted { $0.size > $1.size }
        let total = directories.count
        guard total > 0 else {
            onPartial?(result, 0, 0)
            return result
        }
        onPartial?(result, 0, total)

        let lock = NSLock()
        var done = 0
        let cache = SizeCache.shared

        DispatchQueue.concurrentPerform(iterations: total) { index in
            let url = directories[index]
            let mtime = SizeCache.modificationDate(of: url.path)
            let size: Int64
            if let hit = cache.cached(for: url.path, directoryModified: mtime) {
                size = hit
            } else {
                size = DiskSizer.measure([url.path])[url.path] ?? 0
                if size > 0 { cache.store(path: url.path, size: size, directoryModified: mtime) }
            }

            lock.lock()
            done += 1
            if size > 0 {
                result.append(DiskNode(url: url, size: size, isDirectory: true,
                                       parent: node, markers: markers))
                result.sort { $0.size > $1.size }
            }
            let snapshot = result
            let readyCount = done
            lock.unlock()

            onPartial?(snapshot, readyCount, total)
        }

        cache.save()
        return result.sorted { $0.size > $1.size }
    }

    /// The root is not measured in a separate pass: its weight is the sum of the children, which we
    /// measure anyway. Otherwise the home folder would be walked twice.
    static func makeRoot(_ url: URL) -> DiskNode {
        DiskNode(url: url, size: 0, isDirectory: true)
    }
}
