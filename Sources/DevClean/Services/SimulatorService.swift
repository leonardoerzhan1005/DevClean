import Foundation

struct SimulatorSnapshot {
    var devices: [SimDevice] = []
    var runtimes: [SimRuntime] = []
    var androidEmulators: [AndroidEmulator] = []

    var totalDeviceSize: Int64 { devices.reduce(0) { $0 + $1.size } }
    var unavailable: [SimDevice] { devices.filter { !$0.isAvailable } }
    var neverBooted: [SimDevice] { devices.filter { $0.lastBooted == nil && $0.isAvailable } }
    var androidSize: Int64 { androidEmulators.reduce(0) { $0 + $1.size } }
}

struct CLIError: Error {
    let message: String
}

enum SimulatorService {

    static var isXcodeAvailable: Bool {
        Shell.run("/usr/bin/xcode-select", ["-p"], timeout: 10).ok
    }

    static func scan(progress: @escaping (ScanProgress) -> Void) -> SimulatorSnapshot {
        var snapshot = SimulatorSnapshot()
        progress(ScanProgress(phase: "Simulators", detail: "querying simctl", fraction: 0.1))

        snapshot.runtimes = loadRuntimes()
        snapshot.devices = loadDevices(runtimes: snapshot.runtimes)

        progress(ScanProgress(phase: "Simulators", detail: "measuring image sizes", fraction: 0.45))
        let sizes = DiskSizer.sizes(of: snapshot.devices.map(\.path))
        for index in snapshot.devices.indices {
            snapshot.devices[index].size = sizes[snapshot.devices[index].path.path] ?? 0
        }
        snapshot.devices.sort { $0.size > $1.size }

        for index in snapshot.runtimes.indices {
            let id = snapshot.runtimes[index].identifier
            let matching = snapshot.devices.filter { $0.runtimeIdentifier == id }
            snapshot.runtimes[index].deviceCount = matching.count
            snapshot.runtimes[index].totalDeviceSize = matching.reduce(0) { $0 + $1.size }
        }

        progress(ScanProgress(phase: "Android emulators", detail: "", fraction: 0.8))
        snapshot.androidEmulators = loadAndroidEmulators()

        progress(ScanProgress(phase: "Simulators", detail: "", fraction: 1))
        return snapshot
    }

    // MARK: simctl

    private static func loadRuntimes() -> [SimRuntime] {
        let res = Shell.xcrun(["simctl", "list", "runtimes", "-j"], timeout: 60)
        guard res.ok,
              let data = res.out.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = root["runtimes"] as? [[String: Any]] else { return [] }

        return list.map { item in
            SimRuntime(
                identifier: item["identifier"] as? String ?? "",
                name: item["name"] as? String ?? "Runtime",
                version: item["version"] as? String ?? "",
                isAvailable: item["isAvailable"] as? Bool ?? false,
                buildVersion: item["buildversion"] as? String ?? ""
            )
        }
    }

    private static func loadDevices(runtimes: [SimRuntime]) -> [SimDevice] {
        let res = Shell.xcrun(["simctl", "list", "devices", "-j"], timeout: 60)
        guard res.ok,
              let data = res.out.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let byRuntime = root["devices"] as? [String: [[String: Any]]] else { return [] }

        let runtimeNames = Dictionary(uniqueKeysWithValues: runtimes.map { ($0.identifier, $0.name) })
        let devicesRoot = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Developer/CoreSimulator/Devices")

        var result: [SimDevice] = []
        for (runtimeID, list) in byRuntime {
            for item in list {
                guard let udid = item["udid"] as? String else { continue }
                let dataPath = (item["dataPath"] as? String).map { URL(fileURLWithPath: $0).deletingLastPathComponent() }
                let path = dataPath ?? devicesRoot.appendingPathComponent(udid)

                var lastBooted: Date? = nil
                if let raw = item["lastBootedAt"] as? String {
                    let formatter = ISO8601DateFormatter()
                    formatter.formatOptions = [.withInternetDateTime]
                    lastBooted = formatter.date(from: raw)
                }

                result.append(SimDevice(
                    udid: udid,
                    name: item["name"] as? String ?? "Simulator",
                    runtimeName: runtimeNames[runtimeID] ?? prettyRuntime(runtimeID),
                    runtimeIdentifier: runtimeID,
                    state: item["state"] as? String ?? "Shutdown",
                    isAvailable: item["isAvailable"] as? Bool ?? false,
                    path: path,
                    lastBooted: lastBooted
                ))
            }
        }
        return result
    }

    private static func prettyRuntime(_ identifier: String) -> String {
        identifier
            .replacingOccurrences(of: "com.apple.CoreSimulator.SimRuntime.", with: "")
            .replacingOccurrences(of: "-", with: " ")
    }

    // MARK: Android

    private static func loadAndroidEmulators() -> [AndroidEmulator] {
        let fm = FileManager.default
        let avdRoot = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".android/avd")
        guard let entries = try? fm.contentsOfDirectory(atPath: avdRoot.path) else { return [] }

        let dirs = entries.filter { $0.hasSuffix(".avd") }.map { avdRoot.appendingPathComponent($0) }
        guard !dirs.isEmpty else { return [] }
        let sizes = DiskSizer.sizes(of: dirs)

        return dirs.map { dir in
            var target = ""
            let config = dir.appendingPathComponent("config.ini")
            if let text = try? String(contentsOf: config, encoding: .utf8) {
                for line in text.split(separator: "\n") where line.hasPrefix("image.sysdir.1=") {
                    target = line.replacingOccurrences(of: "image.sysdir.1=", with: "")
                        .trimmingCharacters(in: .whitespaces)
                }
            }
            return AndroidEmulator(
                name: dir.deletingPathExtension().lastPathComponent,
                path: dir,
                size: sizes[dir.path] ?? 0,
                target: target
            )
        }.sorted { $0.size > $1.size }
    }

    // MARK: Deletion

    static func delete(_ device: SimDevice) -> Result<Void, CLIError> {
        let res = Shell.xcrun(["simctl", "delete", device.udid], timeout: 120)
        return res.ok ? .success(()) : .failure(CLIError(message: res.err.trimmingCharacters(in: .whitespacesAndNewlines)))
    }

    static func deleteUnavailable() -> Result<Void, CLIError> {
        let res = Shell.xcrun(["simctl", "delete", "unavailable"], timeout: 300)
        return res.ok ? .success(()) : .failure(CLIError(message: res.err.trimmingCharacters(in: .whitespacesAndNewlines)))
    }

    static func eraseContents(_ device: SimDevice) -> Result<Void, CLIError> {
        let res = Shell.xcrun(["simctl", "erase", device.udid], timeout: 180)
        return res.ok ? .success(()) : .failure(CLIError(message: res.err.trimmingCharacters(in: .whitespacesAndNewlines)))
    }
}
