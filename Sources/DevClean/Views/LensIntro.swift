import SwiftUI
import AppKit

/// Disk map start screen: everything centered — a glass lens,
/// a title, a picker for what to map, and a round button.
struct LensIntro: View {
    @EnvironmentObject private var model: AppModel
    var start: () -> Void
    var skip: (() -> Void)?

    var body: some View {
        VStack(spacing: Theme.Space.l) {
            Spacer(minLength: 0)
            Orb3D(symbol: "magnifyingglass", color: Theme.accent, size: 190)
                .padding(.bottom, Theme.Space.m)
            Text("Disk Map")
                .font(.system(size: 34, weight: .regular))
                .foregroundStyle(.white)
            Text("Shows what takes up space as bubbles: the larger the folder,\nthe bigger the bubble. Move what you don't need to the Trash right here.")
                .font(.system(size: 13.5))
                .foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center)
            targetPicker
                .padding(.top, Theme.Space.s)
            if let skip {
                Button("Show previous map", action: skip)
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
            }
            Spacer(minLength: 0)
            RoundActionButton(title: "Build map", symbol: "circle.hexagongrid.fill", action: start)
                .padding(.bottom, Theme.Space.xl)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var targetTitle: String {
        guard let url = model.diskMapTarget else { return "Home folder" }
        return url.path == "/" ? model.volume.name : url.lastPathComponent
    }

    private var targetIcon: String { model.diskMapTarget?.path ?? NSHomeDirectory() }

    private var targetPicker: some View {
        Menu {
            Button("Home folder") { model.diskMapTarget = nil }
            Button("Entire disk “\(model.volume.name)”") { model.diskMapTarget = URL(fileURLWithPath: "/") }
            Divider()
            Button("Choose folder…") { pick() }
        } label: {
            HStack(spacing: 8) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: targetIcon))
                    .resizable()
                    .frame(width: 18, height: 18)
                Text(targetTitle)
                    .font(.system(size: 13, weight: .semibold))
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .opacity(0.7)
            }
            .foregroundStyle(.white)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        // Background goes on the menu itself: a borderless menu wipes the label's background.
        .padding(.horizontal, 14)
        .frame(height: 32)
        .background(Capsule().fill(Color.white.opacity(0.12)))
        .overlay(Capsule().strokeBorder(Color.hex(0xA9B4FF).opacity(0.35), lineWidth: 1))
        .help("What to show on the map")
    }

    private func pick() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Choose"
        if panel.runModal() == .OK, let url = panel.url { model.diskMapTarget = url }
    }
}
