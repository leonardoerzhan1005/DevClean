import Foundation

enum DockerState: Equatable {
    case notInstalled
    case notRunning
    case ready
}

struct DockerUsageRow: Identifiable, Hashable {
    var type: String            // Images, Containers, Local Volumes, Build Cache
    var totalCount: Int
    var active: Int
    var size: Int64
    var reclaimable: Int64

    var id: String { type }

    var title: String {
        switch type {
        case "Images": return "Images"
        case "Containers": return "Containers"
        case "Local Volumes": return "Volumes"
        case "Build Cache": return "Build cache"
        default: return type
        }
    }

    var symbol: String {
        switch type {
        case "Images": return "square.stack.3d.up.fill"
        case "Containers": return "shippingbox.fill"
        case "Local Volumes": return "externaldrive.fill"
        case "Build Cache": return "hammer.fill"
        default: return "circle"
        }
    }

    var detail: String {
        switch type {
        case "Containers":
            return "\(totalCount) total, \(active) running"
        case "Local Volumes":
            return "\(totalCount) total, \(active) in use · volumes hold databases, check before cleaning"
        default:
            return "\(totalCount) total, \(active) in use"
        }
    }
}

struct DockerStatus: Equatable {
    var state: DockerState = .notInstalled
    var rows: [DockerUsageRow] = []
    var diskImageSize: Int64 = 0      // how much Docker takes up on the macOS disk

    var reclaimable: Int64 { rows.reduce(0) { $0 + $1.reclaimable } }
    var totalUsage: Int64 { rows.reduce(0) { $0 + $1.size } }
}

enum DockerPrune: String, CaseIterable, Identifiable {
    case dangling      // "dangling" layers, always safe
    case unusedImages  // all images without containers
    case buildCache
    case volumes

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dangling: return "Junk layers"
        case .unusedImages: return "Unused images"
        case .buildCache: return "Build cache"
        case .volumes: return "Unused volumes"
        }
    }

    var explanation: String {
        switch self {
        case .dangling:
            return "Untagged layers left over from rebuilds. Does not affect anything that is running."
        case .unusedImages:
            return "All images with no container running on them right now. The ones you need will download or build again."
        case .buildCache:
            return "Intermediate BuildKit layers. The next build will take longer, the result is the same."
        case .volumes:
            return "Volumes not attached to any container. They may hold databases — this is the only irreversible operation."
        }
    }

    var isDangerous: Bool { self == .volumes }

    var arguments: [String] {
        switch self {
        case .dangling:     return ["system", "prune", "-f"]
        case .unusedImages: return ["image", "prune", "-a", "-f"]
        case .buildCache:   return ["builder", "prune", "-a", "-f"]
        case .volumes:      return ["volume", "prune", "-f"]
        }
    }

    var command: String { "docker " + arguments.joined(separator: " ") }
}

enum DockerService {

    static func scan() -> DockerStatus {
        var status = DockerStatus()
        status.diskImageSize = dockerDataSize()

        guard let docker = ToolLocator.path(for: "docker") else {
            status.state = .notInstalled
            return status
        }

        let info = Shell.run(docker, ["info", "--format", "{{.ServerVersion}}"], timeout: 20)
        guard info.ok, !info.trimmedOut.isEmpty else {
            status.state = .notRunning
            return status
        }
        status.state = .ready

        let df = Shell.run(docker, ["system", "df", "--format", "{{json .}}"], timeout: 90)
        guard df.ok else { return status }

        for line in df.out.split(separator: "\n") {
            guard let data = line.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            let type = object["Type"] as? String ?? ""
            guard !type.isEmpty else { continue }
            status.rows.append(DockerUsageRow(
                type: type,
                totalCount: intValue(object["TotalCount"]),
                active: intValue(object["Active"]),
                size: parseSize(object["Size"] as? String ?? "0B"),
                reclaimable: parseSize(object["Reclaimable"] as? String ?? "0B")
            ))
        }
        return status
    }

    static func prune(_ kind: DockerPrune) -> Result<String, CLIError> {
        guard let docker = ToolLocator.path(for: "docker") else {
            return .failure(CLIError(message: "docker not found"))
        }
        let result = Shell.run(docker, kind.arguments, timeout: 1800)
        guard result.ok else {
            return .failure(CLIError(message: (result.err + result.out)
                .trimmingCharacters(in: .whitespacesAndNewlines)))
        }
        return .success(result.out.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    // MARK: Parsing

    private static func intValue(_ value: Any?) -> Int {
        if let number = value as? Int { return number }
        if let number = value as? NSNumber { return number.intValue }
        if let text = value as? String { return Int(text) ?? 0 }
        return 0
    }

    /// Docker prints sizes as strings: "12.34GB", "512.3MB", "1.2kB (45%)".
    static func parseSize(_ text: String) -> Int64 {
        let trimmed = text.split(separator: " ").first.map(String.init) ?? text
        let units: [(suffix: String, multiplier: Double)] = [
            ("TB", 1024 * 1024 * 1024 * 1024), ("GB", 1024 * 1024 * 1024),
            ("MB", 1024 * 1024), ("kB", 1024), ("KB", 1024), ("B", 1)
        ]
        for unit in units where trimmed.uppercased().hasSuffix(unit.suffix.uppercased()) {
            let numberPart = trimmed.dropLast(unit.suffix.count)
            guard let value = Double(numberPart.replacingOccurrences(of: ",", with: ".")) else { continue }
            return Int64(value * unit.multiplier)
        }
        return 0
    }

    private static func dockerDataSize() -> Int64 {
        let candidates = [
            "Library/Containers/com.docker.docker/Data",
            ".colima"
        ].map { URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent($0) }

        let existing = candidates.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !existing.isEmpty else { return 0 }
        let sizes = DiskSizer.sizes(of: existing)
        return existing.reduce(0) { $0 + (sizes[$1.path] ?? 0) }
    }
}
