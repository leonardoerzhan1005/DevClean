import SwiftUI
import AppKit

/// Disk map as bubbles: on the left, the disk and the contents of the current folder as a list
/// with checkboxes; on the right, the same thing as circles, with the circle area proportional
/// to size. Clicking a folder bubble goes inside, clicking a file checks it. Checked items
/// go to the Trash with one button at the bottom.
struct DiskMapView: View {
    @EnvironmentObject private var model: AppModel

    @State private var checked: Set<UUID> = []
    @State private var hovered: UUID? = nil
    @State private var confirmDelete = false
    /// Where the "forward" button returns to after "back".
    @State private var forward: [DiskNode] = []
    @State private var stepping = false
    @State private var showRest = false

    private var current: DiskNode? { model.diskMapCurrent }

    var body: some View {
        VStack(spacing: Theme.Space.l) {
            topBar
            if current == nil {
                EmptyStateView(
                    symbol: "circle.hexagongrid.fill",
                    title: "Disk Map",
                    message: "Every folder and file becomes a bubble whose area is proportional to its size. You see where the space went, no guessing.",
                    actionTitle: "Map the home folder",
                    action: { model.loadDiskMap() })
            } else {
                HStack(alignment: .top, spacing: Theme.Space.xl) {
                    VStack(spacing: Theme.Space.m) {
                        volumeCard
                        folderPanel
                    }
                    .frame(width: 340)
                    bubbleArea
                }
                bottomBar
            }
        }
        .padding(.horizontal, Theme.Space.xl)
        .padding(.top, Theme.Space.xl)
        .padding(.bottom, Theme.Space.l)
        .onAppear {
            if model.diskMapRoot == nil && !model.isLoadingMap { model.loadDiskMap() }
        }
        .onChange(of: current?.id) { _, _ in
            hovered = nil
            showRest = false
            // Any navigation other than "back"/"forward" clears the forward history.
            if stepping { stepping = false } else { forward = [] }
        }
        .confirmationDialog("Move to Trash?", isPresented: $confirmDelete) {
            Button("Move to Trash (\(checkedNodes.count))", role: .destructive) { removeChecked() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(plural(checkedNodes.count, "item", "items")) · \(checkedSize.formattedBytes)\nEverything can be restored from the Trash.")
        }
    }

    // MARK: Header: back and path

    private var topBar: some View {
        HStack(spacing: Theme.Space.m) {
            HStack(spacing: 4) {
                navButton("chevron.left", help: "Back", enabled: current?.parent != nil) {
                    guard let current, current.parent != nil else { return }
                    stepping = true
                    forward.append(current)
                    model.mapGoUp()
                }
                navButton("chevron.right", help: "Forward", enabled: !forward.isEmpty) {
                    guard let next = forward.popLast() else { return }
                    stepping = true
                    model.diskMapCurrent = next
                }
            }
            if let current {
                AdaptiveScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        // Path from the disk root: parts above the map open a new
                        // map of that folder, parts inside it just navigate.
                        ForEach(Array(outerCrumbs(for: current).enumerated()), id: \.offset) { _, url in
                            crumb(icon: url.path, title: url.path == "/" ? model.volume.name : url.lastPathComponent,
                                  isCurrent: false) {
                                checked = []
                                model.loadDiskMap(at: url)
                            }
                            chevron
                        }
                        ForEach(current.breadcrumbs) { node in
                            crumb(icon: node.url.path, title: node.name.isEmpty ? model.volume.name : node.name,
                                  isCurrent: node.id == current.id) {
                                model.diskMapCurrent = node
                            }
                            if node.id != current.id { chevron }
                        }
                    }
                }
            }
            Spacer(minLength: Theme.Space.m)
            if model.isLoadingMap {
                ProgressView().controlSize(.small)
                Text(model.mapTotal > 0 ? "Measuring \(model.mapMeasured) of \(model.mapTotal)" : "Reading…")
                    .font(Theme.Typo.secondary)
                    .foregroundStyle(Theme.textSecondary)
                    .numeric()
            }
            Menu {
                Button("Home folder") { checked = []; model.loadDiskMap() }
                Button("Entire disk") { checked = []; model.loadDiskMap(at: URL(fileURLWithPath: "/")) }
                Divider()
                Button("Choose folder…") { pickFolder() }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12, weight: .bold))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .frame(width: 28, height: 28)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.14)))
            .help("Another folder")
        }
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(Color.white.opacity(0.45))
    }

    private func crumb(icon: String, title: String, isCurrent: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: icon))
                    .resizable()
                    .frame(width: 16, height: 16)
                Text(title)
                    .font(.system(size: 13, weight: isCurrent ? .semibold : .regular))
                    .foregroundStyle(Color.white.opacity(isCurrent ? 1 : 0.8))
                    .lineLimit(1)
            }
        }
        .buttonStyle(.plain)
    }

    /// Folders from the disk root down to the map root (not including it).
    private func outerCrumbs(for node: DiskNode) -> [URL] {
        guard let root = node.breadcrumbs.first else { return [] }
        var urls: [URL] = []
        var url = root.url.deletingLastPathComponent()
        while url.path != "/" && !url.path.isEmpty {
            urls.insert(url, at: 0)
            url = url.deletingLastPathComponent()
        }
        if root.url.path != "/" { urls.insert(URL(fileURLWithPath: "/"), at: 0) }
        return urls
    }

    private func navButton(_ symbol: String, help: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(enabled ? 0.14 : 0.05)))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .help(help)
    }

    // MARK: Left column

    private var volumeCard: some View {
        let v = model.volume
        let total = max(1, Double(v.total))
        let used = Double(v.used)
        let picked = min(Double(checkedSize), used)
        return VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack {
                Text(v.name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Text("\(v.used.formattedBytes) of \(v.total.formattedBytes) used")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.white.opacity(0.75))
                    .numeric()
            }
            // Bar: used space is light, items checked for deletion are pink at the end
            // of the used part, to show how much comes back.
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.12))
                    Capsule().fill(Color.white.opacity(0.85))
                        .frame(width: w * (used - picked) / total)
                    Capsule().fill(LinearGradient(colors: [Color.hex(0x00D4FF), Color.hex(0x0A7CFF)],
                                                  startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(picked > 0 ? 4 : 0, w * picked / total))
                        .offset(x: w * (used - picked) / total)
                }
            }
            .frame(height: 6)
            .animation(Theme.Motion.snappy, value: checkedSize)
        }
        .padding(Theme.Space.l)
        .background(GlassPanel(radius: 16))
    }

    private var folderPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let current {
                HStack(spacing: Theme.Space.m) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: current.url.path))
                        .resizable()
                        .frame(width: 40, height: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(current.name.isEmpty ? "/" : current.name)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text("\(current.size.formattedBytes)  |  \(plural(current.children?.count ?? 0, "item", "items"))")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.white.opacity(0.7))
                            .numeric()
                    }
                    Spacer(minLength: 0)
                }
                .padding([.horizontal, .top], Theme.Space.l)
                .padding(.bottom, Theme.Space.m)

                HStack(spacing: 4) {
                    Text("Select:")
                        .foregroundStyle(Color.white.opacity(0.75))
                    Menu {
                        Button("None") { checked = [] }
                        Button("Everything in this folder") { checked = Set(children.map(\.id)) }
                        Button("Larger than 1 GB") { checked = Set(children.filter { $0.size >= 1_000_000_000 }.map(\.id)) }
                        Button("Files only") { checked = Set(children.filter { !$0.isDirectory }.map(\.id)) }
                    } label: {
                        Text(selectLabel + " ▾")
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                }
                .font(.system(size: 12.5, weight: .medium))
                .padding(.horizontal, Theme.Space.l)
                .padding(.bottom, Theme.Space.s)

                AdaptiveScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(showRest ? allListChildren : listChildren) { node in
                            FileRow(node: node,
                                    checked: checked.contains(node.id),
                                    highlighted: hovered == node.id,
                                    toggle: { toggle(node) },
                                    open: { model.drillInto(node) })
                                .onHover { on in hovered = on ? node.id : (hovered == node.id ? nil : hovered) }
                        }
                        if restCount > 0 && !showRest {
                            Button { withAnimation(Theme.Motion.gentle) { showRest = true } } label: {
                                HStack(spacing: Theme.Space.m) {
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(Color.white.opacity(0.6))
                                        .frame(width: 16)
                                    Text("Other · \(plural(restCount, "item", "items"))")
                                        .font(.system(size: 13.5))
                                        .foregroundStyle(Color.white.opacity(0.8))
                                    Spacer()
                                    Text(restSize.formattedBytes)
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(Color.white.opacity(0.75))
                                        .numeric()
                                    Color.clear.frame(width: 18, height: 18)
                                }
                                .padding(.horizontal, Theme.Space.s + 2)
                                .padding(.vertical, 9)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, Theme.Space.s)
                    .padding(.bottom, Theme.Space.s)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(GlassPanel(radius: 16))
    }

    // MARK: Bubbles

    private var bubbleArea: some View {
        GeometryReader { geo in
            let entries = bubbleEntries
            let bubbles = BubblePack.layout(entries, value: { Double($0.size) },
                                            in: CGRect(origin: .zero, size: geo.size).insetBy(dx: 8, dy: 8),
                                            minShare: 0.34, exponent: 0.4, gap: 10)
            ZStack {
                ForEach(Array(bubbles.enumerated()), id: \.element.item.id) { index, bubble in
                    Button { tap(bubble.item) } label: {
                        BubbleView(entry: bubble.item,
                                   radius: bubble.radius,
                                   rank: index,
                                   checked: bubble.item.node.map { checked.contains($0.id) } ?? false,
                                   highlighted: bubble.item.node?.id == hovered)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(bubble.item.node?.name ?? "Other")
                        .position(bubble.center)
                        .onHover { on in
                            guard let id = bubble.item.node?.id else { return }
                            hovered = on ? id : (hovered == id ? nil : hovered)
                        }
                        .contextMenu { contextMenu(for: bubble.item) }
                }
            }
            .animation(Theme.Motion.gentle, value: model.mapRevision)
            .id(current?.id)
            .transition(.opacity.combined(with: .scale(scale: 0.92)))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(Theme.Motion.gentle, value: current?.id)
    }

    @ViewBuilder
    private func contextMenu(for entry: BubbleEntry) -> some View {
        if let node = entry.node {
            if node.isDirectory {
                Button("Open") { model.drillInto(node) }
            }
            Button(checked.contains(node.id) ? "Deselect" : "Select") { toggle(node) }
            Button("Show in Finder") { Cleaner.revealInFinder(node.url) }
        }
    }

    private func tap(_ entry: BubbleEntry) {
        guard let node = entry.node else { return }
        if node.isDirectory {
            model.drillInto(node)
        } else {
            toggle(node)
        }
    }

    // MARK: Bottom bar

    private var bottomBar: some View {
        HStack(spacing: Theme.Space.xl) {
            Spacer()
            HStack(spacing: Theme.Space.m) {
                Text(checkedNodes.isEmpty
                     ? "Nothing selected"
                     : "\(plural(checkedNodes.count, "item", "items")) selected")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                Rectangle().fill(Color.white.opacity(0.3)).frame(width: 1, height: 14)
                Text(checkedSize.formattedBytes)
                    .font(.system(size: 13))
                    .foregroundStyle(Color.white.opacity(0.75))
                    .numeric()
                    .contentTransition(.numericText())
            }
            Button("Review and delete") { confirmDelete = true }
                .buttonStyle(PrimaryButtonStyle(tint: Color.hex(0x22C3EE)))
                .controlSize(.large)
                .disabled(checkedNodes.isEmpty)
        }
        .animation(Theme.Motion.snappy, value: checked)
    }

    // MARK: Data

    private var children: [DiskNode] { current?.children ?? [] }

    /// The list shows the same as the bubbles; the rest hides under "Other",
    /// as in Space Lens, and expands on click (300 rows at most).
    private static let shown = 12
    private var listChildren: [DiskNode] { Array(children.prefix(Self.shown)) }
    private var allListChildren: [DiskNode] { Array(children.prefix(300)) }
    private var restCount: Int { max(0, children.count - Self.shown) }
    private var restSize: Int64 { children.dropFirst(Self.shown).reduce(0) { $0 + $1.size } }

    private var selectLabel: String {
        if checked.isEmpty { return "Manual" }
        let ids = Set(children.map(\.id))
        return checked.isSuperset(of: ids) && !ids.isEmpty ? "All" : "Manual"
    }

    /// Bubbles get the largest items; the rest collapses into a single "other",
    /// otherwise the small stuff turns into a scatter of unlabeled dots.
    private var bubbleEntries: [BubbleEntry] {
        let shown = Self.shown
        let nonEmpty = children.filter { $0.size > 0 }
        var result = nonEmpty.prefix(shown).map { BubbleEntry(id: $0.id.uuidString, node: $0, size: $0.size, count: 1) }
        let tail = nonEmpty.dropFirst(shown)
        let tailSize = tail.reduce(0) { $0 + $1.size }
        if !tail.isEmpty && tailSize > 0 {
            result.append(BubbleEntry(id: "rest", node: nil, size: tailSize, count: tail.count))
        }
        return result
    }

    private var checkedNodes: [DiskNode] { children.filter { checked.contains($0.id) } }
    private var checkedSize: Int64 { checkedNodes.reduce(0) { $0 + $1.size } }

    private func toggle(_ node: DiskNode) {
        if checked.contains(node.id) { checked.remove(node.id) } else { checked.insert(node.id) }
    }

    private func removeChecked() {
        guard let current else { return }
        let nodes = checkedNodes
        model.clean(targets: nodes.map { Cleaner.Target(url: $0.url, size: $0.size, label: $0.name) })
        let ids = Set(nodes.map(\.id))
        current.children?.removeAll { ids.contains($0.id) }
        current.size = (current.children ?? []).reduce(0) { $0 + $1.size }
        checked.subtract(ids)
        model.mapRevision &+= 1
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Build map"
        if panel.runModal() == .OK, let url = panel.url {
            checked = []
            model.loadDiskMap(at: url)
        }
    }
}

struct BubbleEntry: Identifiable {
    var id: String
    var node: DiskNode?
    var size: Int64
    var count: Int
}

/// List row: checkbox, Finder icon, name, size, entering the folder.
private struct FileRow: View {
    var node: DiskNode
    var checked: Bool
    var highlighted: Bool
    var toggle: () -> Void
    var open: () -> Void

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            CheckBox(on: checked, action: toggle)
            Image(nsImage: NSWorkspace.shared.icon(forFile: node.url.path))
                .resizable()
                .frame(width: 30, height: 30)
            Text(node.name)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: Theme.Space.s)
            Text(node.size.formattedBytes)
                .font(.system(size: 12))
                .foregroundStyle(Color.white.opacity(0.75))
                .numeric()
            if node.isDirectory {
                Button(action: open) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Color.white.opacity(0.6))
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Open folder")
            } else {
                Color.clear.frame(width: 18, height: 18)
            }
        }
        .padding(.horizontal, Theme.Space.s + 2)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(Color.white.opacity(highlighted ? 0.16 : 0)))
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { if node.isDirectory { open() } }
        .onTapGesture { toggle() }
        .animation(Theme.Motion.quick, value: highlighted)
    }
}

/// Square checkbox in pink, as in the big cleaners.
private struct CheckBox: View {
    var on: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(on ? AnyShapeStyle(Color.white) : AnyShapeStyle(Color.white.opacity(0.06)))
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(Color.white.opacity(on ? 0 : 0.45), lineWidth: 1.2)
                if on {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .heavy))
                        .foregroundStyle(Color.hex(0x0047FF))
                }
            }
            .frame(width: 16, height: 16)
        }
        .buttonStyle(.plain)
        .animation(Theme.Motion.snappy, value: on)
    }
}

/// Bubble: a glass circle, the larger the more saturated the pink,
/// with a Finder icon, name and size inside. A checked one gets a pink ring.
private struct BubbleView: View {
    var entry: BubbleEntry
    var radius: CGFloat
    var rank: Int
    var checked: Bool
    var highlighted: Bool

    @State private var shown = !Theme.motionEnabled

    var body: some View {
        let d = radius * 2
        // Large ones are warm pink, small ones cool violet.
        let warmth = max(0, 1 - Double(rank) / 9)
        // Lavender rim and violet glass — like the lens "galaxy".
        ZStack {
            // Glass: almost transparent in the middle, thickening to pink toward the edge.
            // Flat circle: large ones are richer in the logo blue, small ones are
            // calmer. No highlights or glow.
            Circle()
                .fill(Theme.accent.opacity(0.14 + 0.16 * warmth))
            Circle()
                .strokeBorder(highlighted ? Color.white.opacity(0.7) : Theme.accent.opacity(0.35 + 0.25 * warmth),
                              lineWidth: 1)

            content
        }
        .frame(width: d, height: d)
        .overlay {
            if checked {
                Circle()
                    .strokeBorder(Color.hex(0x5A9BFF), lineWidth: max(3, radius * 0.07))
                    .padding(-max(4, radius * 0.06))
            }
        }
        .scaleEffect(shown ? (highlighted ? 1.04 : 1) : 0.5)
        .opacity(shown ? 1 : 0)
        .animation(Theme.Motion.snappy, value: highlighted)
        .animation(Theme.Motion.snappy, value: checked)
        .onAppear {
            guard Theme.motionEnabled else { return }
            withAnimation(Theme.Motion.gentle.delay(Double(rank) * 0.035)) { shown = true }
        }
        .help(entry.node?.url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~") ?? "Other")
    }

    @ViewBuilder
    private var content: some View {
        let showIcon = radius > 38
        let showText = radius > 26
        VStack(spacing: radius * 0.04) {
            if showIcon {
                if let node = entry.node {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: node.url.path))
                        .resizable()
                        .frame(width: radius * 0.62, height: radius * 0.62)
                        .shadow(color: .black.opacity(0.25), radius: 3, y: 2)
                } else {
                    Circle()
                        .fill(Color.white.opacity(0.55))
                        .frame(width: radius * 0.3, height: radius * 0.3)
                }
            }
            if showText {
                Text(entry.node?.name ?? "Other · \(entry.count)")
                    .font(.system(size: min(14, max(9, radius * 0.14)), weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: radius * 1.4)
                Text(entry.size.formattedBytes)
                    .font(.system(size: min(13, max(9, radius * 0.13)), weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.9))
                    .numeric()
            }
        }
    }
}
