import Foundation

/// One "My Activity" entry: a scan or a cleanup.
struct ActivityEntry: Codable, Identifiable, Hashable {
    enum Kind: String, Codable { case scan, clean }

    var id = UUID()
    var date: Date
    var kind: Kind
    /// The section the cleanup was run from (`AppSection` rawValue).
    var section: String
    /// For a cleanup — how much was freed, for a scan — how much was found.
    var bytes: Int64
    var items: Int = 0

    var appSection: AppSection? { AppSection(rawValue: section) }
}

/// The log is stored in Application Support/DevClean/activity.json.
/// We keep the last 500 entries — enough for years.
enum ActivityLog {
    private static var url: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("DevClean", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("activity.json")
    }

    static func load() -> [ActivityEntry] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([ActivityEntry].self, from: data)) ?? []
    }

    static func save(_ entries: [ActivityEntry]) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(Array(entries.suffix(500))) else { return }
        try? data.write(to: url, options: .atomic)
    }

    /// A plausible history for screenshots — not written to disk.
    static func demo() -> [ActivityEntry] {
        let cal = Calendar.current
        let now = Date()
        let plan: [(Int, ActivityEntry.Kind, AppSection, Int64, Int)] = [
            (1, .clean, .caches, 6_400_000_000, 14), (1, .scan, .dashboard, 41_000_000_000, 48),
            (4, .clean, .projects, 3_100_000_000, 22), (9, .clean, .simulators, 8_900_000_000, 3),
            (12, .scan, .dashboard, 52_000_000_000, 46), (16, .clean, .apps, 2_300_000_000, 2),
            (23, .clean, .caches, 4_800_000_000, 9), (30, .clean, .system, 1_200_000_000, 31),
            (37, .clean, .projects, 5_600_000_000, 40), (44, .clean, .bigFiles, 7_300_000_000, 5),
            (52, .clean, .caches, 3_900_000_000, 11), (60, .clean, .projects, 2_200_000_000, 17),
            (68, .clean, .simulators, 4_100_000_000, 2), (75, .clean, .diskMap, 1_700_000_000, 6),
        ]
        return plan.map { days, kind, section, bytes, items in
            ActivityEntry(date: cal.date(byAdding: .day, value: -days, to: now) ?? now,
                          kind: kind, section: section.rawValue, bytes: bytes, items: items)
        }.sorted { $0.date < $1.date }
    }
}
