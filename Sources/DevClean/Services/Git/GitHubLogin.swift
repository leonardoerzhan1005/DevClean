import AppKit
import Foundation

/// Signing in to GitHub through the browser. No password is entered in DevClean:
/// `gh` issues a one-time code, the user confirms it on the GitHub page,
/// and the access token stays with `gh` in the keychain.
@MainActor
final class GitHubLogin: ObservableObject {

    enum Phase: Equatable {
        case idle
        case starting
        /// The code is shown and copied; waiting for confirmation in the browser.
        case waiting(code: String)
        case done
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle

    private var process: Process?

    var isRunning: Bool {
        switch phase {
        case .starting, .waiting: return true
        default: return false
        }
    }

    func start() {
        guard !isRunning else { return }
        guard let gh = ToolLocator.path(for: "gh") else {
            phase = .failed("The gh program was not found.")
            return
        }
        phase = .starting

        let process = Process()
        process.executableURL = URL(fileURLWithPath: gh)
        process.arguments = ["auth", "login", "--web", "--hostname", "github.com", "--git-protocol", "https"]
        var environment = ProcessInfo.processInfo.environment
        // We open the page ourselves — in the user's default browser.
        environment["GH_BROWSER"] = "/usr/bin/true"
        environment["NO_COLOR"] = "1"
        process.environment = environment
        process.standardInput = FileHandle.nullDevice

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let text = String(decoding: handle.availableData, as: UTF8.self)
            guard let code = GitHosting.deviceCode(in: text) else { return }
            Task { @MainActor [weak self] in self?.show(code: code) }
        }
        process.terminationHandler = { [weak self] finished in
            pipe.fileHandleForReading.readabilityHandler = nil
            let ok = finished.terminationStatus == 0
            Task { @MainActor [weak self] in
                guard let self, self.process === finished else { return }
                self.process = nil
                self.phase = ok ? .done : .failed("Sign-in was not completed. Try again.")
            }
        }

        do {
            try process.run()
            self.process = process
        } catch {
            phase = .failed("Couldn't start gh.")
        }
    }

    func cancel() {
        let running = process
        process = nil
        running?.terminate()
        phase = .idle
    }

    private func show(code: String) {
        guard process != nil, case .starting = phase else { return }
        phase = .waiting(code: code)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(code, forType: .string)
        if let page = URL(string: "https://github.com/login/device") {
            NSWorkspace.shared.open(page)
        }
    }
}
