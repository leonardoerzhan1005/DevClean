import Foundation

struct ShellResult {
    let status: Int32
    let out: String
    let err: String
    var ok: Bool { status == 0 }
    var trimmedOut: String { out.trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// A thin wrapper over Process with a timeout and safe reading of both pipes.
enum Shell {

    /// How many subprocesses may be held at once.
    ///
    /// Every run blocks a thread on `waitUntilExit`, and we are called from inside
    /// `concurrentPerform`. Without a ceiling libdispatch sees blocked workers,
    /// adds new ones — and scanning spun up to two hundred threads
    /// on ten cores. In a crowd like that the main thread can't get to a click in time.
    private static let slots = DispatchSemaphore(
        value: max(2, min(6, ProcessInfo.processInfo.activeProcessorCount - 2)))

    /// One shared queue for the whole app instead of a new one per call.
    private static let readQueue = DispatchQueue(label: "devclean.shell.read",
                                                 attributes: .concurrent)

    @discardableResult
    static func run(_ executable: String,
                    _ arguments: [String],
                    cwd: URL? = nil,
                    timeout: TimeInterval = 120,
                    env: [String: String]? = nil,
                    input: Data? = nil,
                    onErrorLine: (@Sendable (String) -> Void)? = nil) -> ShellResult {
        slots.wait()
        defer { slots.signal() }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let cwd { process.currentDirectoryURL = cwd }
        if let env {
            var merged = ProcessInfo.processInfo.environment
            for (key, value) in env { merged[key] = value }
            process.environment = merged
        }

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        // The patch for `git apply` comes through stdin: a temporary file is unnecessary here,
        // and keeping it on disk between commands is one more reason for a race.
        let inPipe = input.map { _ in Pipe() }
        process.standardInput = inPipe ?? FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return ShellResult(status: -1, out: "", err: "\(error)")
        }

        let box = OutputBox()
        let group = DispatchGroup()

        if let inPipe, let input {
            // Write on a separate thread: a patch larger than the pipe buffer (64 KB)
            // would block the write before git starts reading.
            group.enter()
            readQueue.async {
                let handle = inPipe.fileHandleForWriting
                try? handle.write(contentsOf: input)
                try? handle.close()
                group.leave()
            }
        }

        group.enter()
        readQueue.async {
            box.out = outPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        group.enter()
        readQueue.async {
            let handle = errPipe.fileHandleForReading
            guard let onErrorLine else {
                box.err = handle.readDataToEndOfFile()
                group.leave()
                return
            }

            // Git progress goes to stderr and updates one line with a carriage
            // return: "Writing objects:  47% (8/17)\r". Waiting for the end of the output
            // is not an option here — the whole point is to show it as it goes.
            var buffer = Data()
            while true {
                let chunk = handle.availableData
                if chunk.isEmpty { break }
                box.err.append(chunk)
                buffer.append(chunk)
                while let index = buffer.firstIndex(where: { $0 == 0x0a || $0 == 0x0d }) {
                    let line = String(decoding: buffer[buffer.startIndex..<index], as: UTF8.self)
                    buffer.removeSubrange(buffer.startIndex...index)
                    let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { onErrorLine(trimmed) }
                }
            }
            group.leave()
        }

        let watchdog = DispatchWorkItem {
            if process.isRunning { process.terminate() }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: watchdog)

        process.waitUntilExit()
        watchdog.cancel()
        group.wait()

        return ShellResult(status: process.terminationStatus,
                           out: String(decoding: box.out, as: UTF8.self),
                           err: String(decoding: box.err, as: UTF8.self))
    }

    /// Run an sh script: $1, $2… are the passed arguments.
    static func sh(_ script: String, _ args: [String] = [], timeout: TimeInterval = 120) -> ShellResult {
        run("/bin/sh", ["-c", script, "devclean"] + args, timeout: timeout)
    }

    static func xcrun(_ args: [String], timeout: TimeInterval = 120) -> ShellResult {
        run("/usr/bin/xcrun", args, timeout: timeout)
    }
}

private final class OutputBox: @unchecked Sendable {
    var out = Data()
    var err = Data()
}
