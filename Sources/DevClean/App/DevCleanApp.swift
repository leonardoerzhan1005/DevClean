import SwiftUI
import AppKit

@main
struct DevCleanApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    /// `@State` rather than `@StateObject` on purpose: the model has to be kept alive, but
    /// subscribing to it here is not allowed. `@StateObject` rebuilt the whole scene
    /// body — the window, the menu and the menu bar panel — on every model change,
    /// that is dozens of times per scan. The main thread went entirely into building the
    /// SwiftUI graph and stopped responding to clicks.
    /// The views that need the model subscribe to it through @EnvironmentObject.
    @State private var model = AppModel()

    /// The only thing the scene body has to depend on: whether to show the icon.
    @StateObject private var menuBar = MenuBarVisibility.shared

    @AppStorage("sidebarCollapsed") private var sidebarCollapsed = false

    init() {
        HeadlessReport.runIfRequested()
        SnapshotRunner.runIfRequested()
    }

    var body: some Scene {
        WindowGroup(id: MainWindow.id) {
            RootView()
                .environmentObject(model)
                // It used to be 1080 because the layout fell apart any narrower. Now
                // list columns drop out on their own as the window narrows, and the layout
                // is checked at 820 — the window can sit next to an editor.
                .frame(minWidth: 880, minHeight: 640)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1240, height: 820)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .toolbar) {
                Button("Rescan") { model.scan() }
                    .keyboardShortcut("r", modifiers: .command)
                Button(sidebarCollapsed ? "Expand Sidebar" : "Collapse Sidebar") {
                    withAnimation(Theme.Motion.gentle) { sidebarCollapsed.toggle() }
                }
                .keyboardShortcut("s", modifiers: [.command, .control])
                Divider()
                // ⌘1…⌘9 for the sections — as in Mail and Finder. Settings
                // take the standard ⌘, regardless of their place in the list.
                ForEach(Array(AppSection.allCases.enumerated()), id: \.element) { index, section in
                    let item = Button(section.title) { model.section = section }
                    if section == .settings {
                        item.keyboardShortcut(",", modifiers: .command)
                    } else if index < 9 {
                        item.keyboardShortcut(KeyEquivalent(Character("\(index + 1)")),
                                              modifiers: .command)
                    } else {
                        item
                    }
                }
            }
        }

        MenuBarExtra("DevClean", systemImage: "sparkles",
                     isInserted: Binding(
                        get: { menuBar.isOn },
                        set: { value in
                            // SwiftUI writes the current value here on every
                            // scene update (activation, display changes).
                            // Writing to `@Published settings` publishes a change
                            // even for the same value, and in the middle of a view
                            // update — hence thousands of "Publishing changes from
                            // within view updates". Write only a real change,
                            // and only after the current render pass.
                            guard value != model.settings.showMenuBarIcon else { return }
                            DispatchQueue.main.async { model.settings.showMenuBarIcon = value }
                        })) {
            MenuBarPanel().environmentObject(model)
        }
        .menuBarExtraStyle(.window)
    }
}

/// The main window's identifier: the menu bar panel reopens it
/// if the window was closed while the app stayed alive for the icon.
enum MainWindow {
    static let id = "main"
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        if CommandLine.arguments.contains("--front") { bringToFront() }
    }

    /// `--front` — bring the window to the main screen above the others.
    /// Needed for taking screenshots and debugging on a multi-display setup.
    private func bringToFront() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            guard let window = NSApp.windows.first(where: { $0.canBecomeMain }) else { return }
            window.level = .floating
            if let screen = NSScreen.screens.first {
                let size = window.frame.size
                window.setFrameOrigin(CGPoint(x: screen.frame.midX - size.width / 2,
                                              y: screen.frame.midY - size.height / 2))
            }
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    /// While the menu bar icon is on, the app lives without a window too:
    /// otherwise closing the window also killed the menu bar panel. Without the icon,
    /// closing the window still quits the app.
    @MainActor
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !MenuBarVisibility.shared.isOn
    }
}
