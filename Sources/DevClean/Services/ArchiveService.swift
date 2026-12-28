import Foundation

/// Packs a project into a zip before deletion — for code that is abandoned but
/// a pity to throw away. Dependencies stay out of the archive: they are rebuildable
/// and weigh more than the sources themselves.
enum ArchiveService {

    struct ArchiveResult {
        var archive: URL
        var archiveSize: Int64
        var originalSize: Int64
    }

    static func archive(project: DevProject,
                        to destination: URL,
                        excludingJunk: Bool) -> Result<ArchiveResult, CLIError> {
        let parent = project.url.deletingLastPathComponent()
        let folder = project.url.lastPathComponent

        try? FileManager.default.removeItem(at: destination)

        var arguments = ["-r", "-q", "-X", destination.path, folder]
        if excludingJunk && !project.junk.isEmpty {
            arguments.append("-x")
            for entry in project.junk {
                let full = entry.path.path
                let base = parent.path + "/"
                guard full.hasPrefix(base) else { continue }
                let relative = String(full.dropFirst(base.count))
                arguments.append("\(relative)/*")
                arguments.append(relative)
            }
        }

        let result = Shell.run("/usr/bin/zip", arguments, cwd: parent, timeout: 3600)
        // zip returns 12 ("nothing to do") when all the content is filtered out —
        // that is a failure too, the archive would be empty.
        guard result.status == 0 else {
            return .failure(CLIError(message: result.err.isEmpty
                                     ? "zip exited with code \(result.status)"
                                     : result.err.trimmingCharacters(in: .whitespacesAndNewlines)))
        }

        let attrs = try? FileManager.default.attributesOfItem(atPath: destination.path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        guard size > 0 else {
            return .failure(CLIError(message: "The archive came out empty — leaving the folder untouched"))
        }

        return .success(ArchiveResult(archive: destination,
                                      archiveSize: size,
                                      originalSize: project.totalSize))
    }

    static func suggestedArchiveURL(for project: DevProject) -> URL {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let stamp = formatter.string(from: Date())
        let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory())
        return downloads.appendingPathComponent("\(project.name)-\(stamp).zip")
    }
}
