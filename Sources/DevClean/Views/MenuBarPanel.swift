import SwiftUI
import AppKit
import Darwin

/// Menu bar panel: dark "glass" with tiles — how much can be
/// freed up, disk, memory, CPU and what the tools have piled up.
/// The full interface lives in the window; the tiles lead into it.
struct MenuBarPanel: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var stats = SystemStats()
    @Environment(\.isSnapshotRendering) private var isSnapshot
    @Environment(\.openWindow) private var openWindow

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        VStack(spacing: 12) {
            header
            hero
            LazyVGrid(columns: columns, spacing: 10) {
                diskTile
                memoryTile
                cpuTile
                tile(symbol: "cube.box.fill", color: .hex(0x7F8AFA), title: "Projects",
                     value: model.hasScannedOnce ? model.projectJunkTotal.formattedBytes : "—",
                     caption: model.hasScannedOnce ? plural(model.projects.count, "project", "projects") : "not scanned yet",
                     section: .projects)
                tile(symbol: "shippingbox.fill", color: .hex(0x22C3EE), title: "Caches",
                     value: model.hasScannedOnce ? model.deletableCachesTotal.formattedBytes : "—",
                     caption: "global caches", section: .caches)
                tile(symbol: "iphone.gen3", color: .hex(0x2F7BFF), title: "Simulators",
                     value: model.hasScannedOnce ? model.simulatorsTotal.formattedBytes : "—",
                     caption: "iOS and Android", section: .simulators)
            }
            footer
        }
        .padding(14)
        .frame(width: 360)
        .background(background)
        .environment(\.colorScheme, .dark)
        .monospacedDigit()
        .animation(Theme.Motion.gentle, value: model.reclaimableTotal)
        .animation(Theme.Motion.gentle, value: model.isScanning)
        .onAppear { if !isSnapshot { stats.start() } }
        .onDisappear { stats.stop() }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            BrandMark(size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(Host.current().localizedName ?? "This Mac")
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text("macOS \(ProcessInfo.processInfo.operatingSystemVersion.majorVersion)")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.55))
            }
            Spacer()
            iconButton("gearshape.fill", help: "Settings") { open(.settings) }
            iconButton("power", help: "Quit DevClean") { NSApp.terminate(nil) }
        }
        .foregroundStyle(.white)
    }

    private func iconButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.8))
                .frame(width: 26, height: 26)
                .background(Circle().fill(.white.opacity(0.10)))
        }
        .buttonStyle(.plain)
        .help(help)
    }

    // MARK: Main card

    private var hero: some View {
        HStack(spacing: 14) {
            Orb3D(symbol: "sparkles", color: .hex(0x2F7BFF), shape: .squircle, size: 58, tilt: 0.6)
                .frame(width: 66, height: 66)
            VStack(alignment: .leading, spacing: 3) {
                Text(model.isScanning ? "Scanning…" : (model.hasScannedOnce ? "Can be freed up" : "Smart check"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.7))
                Text(model.hasScannedOnce ? model.reclaimableTotal.formattedBytes : "Not scanned yet")
                    .font(.system(size: model.hasScannedOnce ? 24 : 18, weight: .semibold))
                    .contentTransition(.numericText())
                    .foregroundStyle(.white)
                Text(lastScanText)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.5))
            }
            Spacer(minLength: 0)
            Button {
                if model.hasScannedOnce && !model.isScanning { open(.dashboard) } else { model.scan() }
            } label: {
                Group {
                    if model.isScanning {
                        ProgressView().controlSize(.small).tint(.white)
                    } else {
                        Text(model.hasScannedOnce ? "Review" : "Scan")
                    }
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 74, height: 30)
                .background(Capsule().fill(Theme.brandGradient))

            }
            .buttonStyle(.plain)
            .disabled(model.isScanning)
        }
        .padding(14)
        .background(card(tint: .hex(0x2F7BFF)))
    }

    private var lastScanText: String {
        if model.isScanning { return "measuring junk in projects and caches" }
        guard let date = model.lastScan else { return "finds junk in projects and caches" }
        return "scanned " + date.formatted(.relative(presentation: .named).locale(Locale.ui))
    }

    // MARK: Tiles

    private var diskTile: some View {
        tileShell(symbol: "internaldrive.fill", color: .hex(0x7F8AFA), title: model.volume.name, section: .diskMap) {
            Text(model.volume.free.formattedBytes)
                .font(.system(size: 17, weight: .semibold))
            Text("free of \(model.volume.total.formattedBytes)")
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.55))
                .lineLimit(1)
            bar(model.volume.total > 0 ? Double(model.volume.used) / Double(model.volume.total) : 0,
                color: .hex(0x7F8AFA))
        }
    }

    private var memoryTile: some View {
        tileShell(symbol: "memorychip.fill", color: .hex(0x2F7BFF), title: "Memory", section: nil) {
            Text(stats.memoryUsed.formattedBytes)
                .font(.system(size: 17, weight: .semibold))
            Text("used of \(stats.memoryTotal.formattedBytes)")
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.55))
                .lineLimit(1)
            bar(stats.memoryFraction, color: .hex(0x5EDC7A))
        }
    }

    private var cpuTile: some View {
        tileShell(symbol: "cpu.fill", color: .hex(0x8E9AAF), title: "CPU", section: nil) {
            Text("\(Int((stats.cpuLoad * 100).rounded()))%")
                .font(.system(size: 17, weight: .semibold))
                .contentTransition(.numericText())
            Text(plural(ProcessInfo.processInfo.activeProcessorCount, "core", "cores"))
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.55))
            bar(stats.cpuLoad, color: .hex(0xFF9A4D))
        }
    }

    private func tile(symbol: String, color: Color, title: String, value: String,
                      caption: String, section: AppSection) -> some View {
        tileShell(symbol: symbol, color: color, title: title, section: section) {
            Text(value)
                .font(.system(size: 17, weight: .semibold))
                .contentTransition(.numericText())
            Text(caption)
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.55))
                .lineLimit(1)
        }
    }

    private func tileShell<Content: View>(symbol: String, color: Color, title: String, section: AppSection?,
                                          @ViewBuilder content: () -> Content) -> some View {
        let body = VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 7) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(LinearGradient(colors: [color.blend(with: .white, by: 0.2), color],
                                             startPoint: .top, endPoint: .bottom)))
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if section != nil {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white.opacity(0.35))
                }
            }
            .padding(.bottom, 4)
            content()
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
        .padding(12)
        .background(card(tint: color))

        return Group {
            if let section {
                Button { open(section) } label: { body.contentShape(Rectangle()) }
                    .buttonStyle(TileButtonStyle())
            } else {
                body
            }
        }
    }

    private func bar(_ fraction: Double, color: Color) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.12))
                Capsule().fill(color)
                    .frame(width: max(4, geo.size.width * min(1, max(0, fraction))))
            }
        }
        .frame(height: 4)
        .padding(.top, 3)
        .animation(Theme.Motion.gentle, value: fraction)
    }

    private func card(tint: Color) -> some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(Theme.card)
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Theme.stroke, lineWidth: 1))
    }

    // MARK: Footer and background

    private var footer: some View {
        Button { open(nil) } label: {
            HStack {
                Text("Open DevClean")
                Spacer()
                Image(systemName: "arrow.up.forward.app")
            }
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(height: 34)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(0.10)))
            .contentShape(Rectangle())
        }
        .buttonStyle(TileButtonStyle())
    }

    private var background: some View {
        ZStack {
            LinearGradient(colors: [Theme.canvasTop, Theme.canvasBottom], startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
    }

    // MARK: Window

    private func open(_ section: AppSection?) {
        if let section { model.section = section }
        NSApp.activate(ignoringOtherApps: true)
        for window in NSApp.windows where window.canBecomeMain {
            window.makeKeyAndOrderFront(nil)
            return
        }
        // The window was closed but the app stays alive for the menu bar icon:
        // SwiftUI has already destroyed it, so we create it again.
        openWindow(id: MainWindow.id)
    }
}

private struct TileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        TileHover(configuration: configuration)
    }

    private struct TileHover: View {
        let configuration: ButtonStyleConfiguration
        @State private var hover = false
        var body: some View {
            configuration.label
                .brightness(hover ? 0.06 : 0)
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(.easeOut(duration: 0.15), value: hover)
                .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
                .onHover { hover = $0 }
        }
    }
}

/// Memory and CPU load — polled every two seconds,
/// only while the panel is open.
@MainActor
final class SystemStats: ObservableObject {
    @Published var memoryUsed: Int64 = 0
    @Published var cpuLoad: Double = 0
    let memoryTotal = Int64(ProcessInfo.processInfo.physicalMemory)

    var memoryFraction: Double { memoryTotal > 0 ? Double(memoryUsed) / Double(memoryTotal) : 0 }

    private var timer: Timer?
    private var lastTicks: (busy: UInt64, total: UInt64)?

    init() { sample() }

    func start() {
        sample()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.sample() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func sample() {
        // Memory: active + inactive non-compressible + wired + compressed —
        // roughly what Activity Monitor calls "Memory Used".
        var vm = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        let ok = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        if ok == KERN_SUCCESS {
            let page = Int64(vm_kernel_page_size)
            let used = Int64(vm.active_count) + Int64(vm.wire_count) + Int64(vm.compressor_page_count)
                - Int64(vm.purgeable_count)
            memoryUsed = max(0, used) * page
        }

        var load = host_cpu_load_info()
        var cpuCount = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let cpuOK = withUnsafeMutablePointer(to: &load) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(cpuCount)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &cpuCount)
            }
        }
        if cpuOK == KERN_SUCCESS {
            let user = UInt64(load.cpu_ticks.0), system = UInt64(load.cpu_ticks.1)
            let idle = UInt64(load.cpu_ticks.2), nice = UInt64(load.cpu_ticks.3)
            let busy = user + system + nice
            let total = busy + idle
            if let last = lastTicks, total > last.total {
                cpuLoad = Double(busy - last.busy) / Double(total - last.total)
            }
            lastTicks = (busy, total)
        }
    }
}
