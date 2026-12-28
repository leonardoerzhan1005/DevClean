import SwiftUI

struct DockerCard: View {
    @EnvironmentObject private var model: AppModel
    var density: RowDensity = .full
    @State private var pending: DockerPrune? = nil
    @State private var confirming = false

    private var status: DockerStatus { model.docker }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            header

            switch status.state {
            case .notInstalled:
                note("Docker is not installed — this section has no effect.", Theme.textTertiary, "info.circle")
            case .notRunning:
                VStack(alignment: .leading, spacing: 8) {
                    note("Docker is installed, but the daemon is not running. Start Docker Desktop to see the breakdown and clean from inside.",
                         Theme.warn, "exclamationmark.triangle")
                    Button("Check again") { model.refreshDocker() }
                        .buttonStyle(SoftButtonStyle())
                }
            case .ready:
                usageRows
                slackWarning
                actions
            }
        }
        .card()
        // The daemon state switches between "checking", "not installed" and
        // "ready" — different layouts, and an abrupt swap looks like a glitch.
        .animation(Theme.Motion.gentle, value: status.state)
        .animation(Theme.Motion.gentle, value: status.reclaimable)
        .confirmationDialog(pending?.title ?? "", isPresented: $confirming) {
            if let kind = pending {
                Button(kind.isDangerous ? "Delete volumes" : "Run",
                       role: .destructive) { model.pruneDocker(kind) }
            }
            Button("Cancel", role: .cancel) { pending = nil }
        } message: {
            if let kind = pending {
                Text("\(kind.explanation)\n\nCommand: \(kind.command)\n\nThis action cannot be undone — Docker does not use the Trash.")
            }
        }
    }

    private static let volumesColor = Color.hex(0x8DB8FF)

    private var caption: String {
        let disk = status.diskImageSize > 0 ? "takes up \(status.diskImageSize.formattedBytes) on the Mac disk" : nil
        switch status.state {
        case .ready: return ["Running", disk].compactMap { $0 }.joined(separator: " · ")
        case .notRunning: return ["Not running", disk].compactMap { $0 }.joined(separator: " · ")
        case .notInstalled: return "Not installed"
        }
    }

    private var header: some View {
        HStack(spacing: Theme.Space.m) {
            SystemIcon(name: "KEXT", fallback: "shippingbox.fill")
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("Docker").font(.headline)
                Text(caption)
                    .font(.callout)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            Spacer()
            if status.state == .ready {
                Text(status.totalUsage.formattedBytes)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .numeric()
                    .help("In use inside Docker")
            }
        }
    }

    private func isVolumes(_ row: DockerUsageRow) -> Bool { row.type == "Local Volumes" }

    /// Volumes are counted separately: Docker calls them "unused", but they hold databases.
    private var usageRows: some View {
        let total = Double(max(status.totalUsage, 1))
        let volumes = status.rows.filter(isVolumes).reduce(Int64(0)) { $0 + $1.reclaimable }
        let free = status.reclaimable - volumes
        let used = max(0, status.totalUsage - status.reclaimable)
        let top = Double(max(status.rows.map(\.size).max() ?? 0, 1))
        return VStack(alignment: .leading, spacing: Theme.Space.m) {
            TickBar(segments: [
                TickSegment(share: Double(free) / total, color: Theme.accent),
                TickSegment(share: Double(volumes) / total, color: Self.volumesColor),
                TickSegment(share: Double(used) / total, color: Color.primary.opacity(0.5)),
            ])
            .frame(height: 14)
            HStack(spacing: Theme.Space.l) {
                LegendDot(color: Theme.accent, title: "Reclaimable", value: free.formattedBytes)
                if volumes > 0 {
                    LegendDot(color: Self.volumesColor, title: "Volumes without containers", value: volumes.formattedBytes)
                }
                LegendDot(color: Color.primary.opacity(0.5), title: "In use", value: used.formattedBytes)
            }
            .lineLimit(1)

            VStack(spacing: 0) {
                ForEach(status.rows) { row in
                    Rectangle().fill(Theme.stroke).frame(height: 1)
                    HStack(spacing: Theme.Space.m) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.title)
                                .font(Theme.Typo.body.weight(.semibold))
                                .foregroundStyle(Theme.textPrimary)
                            Text(row.detail)
                                .font(Theme.Typo.caption.weight(.regular))
                                .foregroundStyle(Theme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: Theme.Space.s)
                        if density.showsWeight {
                            TickBar(segments: [
                                TickSegment(share: Double(row.reclaimable) / top,
                                            color: isVolumes(row) ? Self.volumesColor : Theme.accent),
                                TickSegment(share: Double(max(0, row.size - row.reclaimable)) / top,
                                            color: Color.primary.opacity(0.5)),
                            ])
                            .frame(width: 126, height: 10)
                        }
                        VStack(alignment: .trailing, spacing: 0) {
                            Text(row.size.formattedBytes)
                                .font(Theme.Typo.metric(13))
                                .foregroundStyle(Theme.textPrimary)
                            if row.reclaimable > 0 {
                                Text((isVolumes(row) ? "without containers: " : "reclaimable: ") + row.reclaimable.formattedBytes)
                                    .font(Theme.Typo.caption.weight(.regular))
                                    .foregroundStyle(Theme.textTertiary)
                            }
                        }
                        .lineLimit(1)
                        .frame(width: 160, alignment: .trailing)
                    }
                    .padding(.vertical, Theme.Space.s + 2)
                }
            }
        }
    }

    /// The gap between "taken on disk" and "in use inside" is the least
    /// obvious point for a developer: prune does not give it back.
    @ViewBuilder
    private var slackWarning: some View {
        let slack = status.diskImageSize - status.totalUsage
        if slack > 5 * 1024 * 1024 * 1024 {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Theme.warn)
                    Text("\(slack.formattedBytes) wasted by the disk image")
                        .font(Theme.Typo.secondary.weight(.semibold))
                        .foregroundStyle(Theme.warn)
                }
                Text("Docker uses \(status.totalUsage.formattedBytes) inside, but the virtual disk file has grown to \(status.diskImageSize.formattedBytes) and does not shrink on its own. Cleaning images frees space inside, but on the Mac disk only Docker Desktop → Settings → Resources → Disk image size (reduce it) or Troubleshoot → Clean / Purge data gives it back.")
                    .font(Theme.Typo.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(Theme.Space.m)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.xs, style: .continuous).fill(Theme.warn.opacity(0.09)))
            .transition(.opacity.combined(with: .offset(y: -6)))
        }
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text("Clean from inside Docker")
                .font(Theme.Typo.secondary.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
            HStack(spacing: Theme.Space.s) {
                // Labels were truncated to "Unuse…" — two different buttons
                // became indistinguishable. Better to let the row scroll.
                AdaptiveScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Theme.Space.s) {
                        ForEach(DockerPrune.allCases) { kind in
                            Button(kind.title) {
                                pending = kind
                                confirming = true
                            }
                            .buttonStyle(SoftButtonStyle(tint: kind.isDangerous ? Theme.danger : Theme.accent))
                            .disabled(model.isCleaning)
                            .fixedSize()
                        }
                    }
                    .padding(.vertical, 1)
                }
                Spacer(minLength: Theme.Space.s)
                RowIconButton(symbol: "arrow.clockwise", tint: Theme.textTertiary,
                              help: "Refresh data from Docker") {
                    model.refreshDocker()
                }
            }
        }
    }

    private func note(_ text: String, _ color: Color, _ symbol: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 14))
                .foregroundStyle(color)
                .padding(.top, 1)
            Text(text)
                .font(Theme.Typo.secondary)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
    }
}
