import SwiftUI

/// Scan screen laid out like Overview after it: a card on top with the
/// overall bar and "Stop", below it four stage cards with their own
/// icons and bars. The layout doesn't rearrange during the scan: only the
/// content changes, so nothing jumps.
struct ScanMosaic: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let stages = model.stages
        VStack(spacing: Theme.Space.l) {
            ScanHeader(stage: stages.first { $0.state == .running },
                       done: stages.filter { $0.state == .done }.count,
                       total: stages.count,
                       fraction: model.overallFraction,
                       stop: model.stopScan)
            Grid(horizontalSpacing: Theme.Space.l, verticalSpacing: Theme.Space.l) {
                ForEach(Array(stride(from: 0, to: stages.count, by: 2)), id: \.self) { start in
                    GridRow {
                        ForEach(stages[start..<min(start + 2, stages.count)]) { StageCard(stage: $0) }
                    }
                }
            }
            // The system dialog appears mid-scan and is alarming without an explanation.
            if stages.contains(where: { $0.id == "projects" && $0.state == .running }) {
                Label("If macOS asks for access to a folder, click Allow: otherwise projects in it won't make the list.",
                      systemImage: "hand.raised")
                    .font(.callout)
                    .foregroundStyle(Theme.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(.opacity)
            }
        }
        .animation(Theme.Motion.gentle, value: stages.map(\.state))
    }

    static func verb(for id: String?) -> String {
        switch id {
        case "projects":   return "Looking for junk in projects…"
        case "caches":     return "Weighing caches…"
        case "docker":     return "Checking Docker…"
        case "simulators": return "Measuring simulators…"
        case nil:          return "Wrapping up…"
        default:           return "Scanning…"
        }
    }

    /// The same icons these sections have on Overview.
    static func icon(for id: String) -> String {
        switch id {
        case "projects":   return SystemIcon.name(for: .projects)
        case "caches":     return SystemIcon.name(for: .caches)
        case "simulators": return SystemIcon.name(for: .simulators)
        case "docker":     return "KEXT"
        default:           return "MagnifyingGlassIcon"
        }
    }
}

// MARK: - Overall progress

private struct ScanHeader: View {
    var stage: ScanStage?
    var done: Int
    var total: Int
    var fraction: Double
    var stop: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(spacing: Theme.Space.m) {
                SystemIcon(name: SystemIcon.disk, fallback: "internaldrive")
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(ScanMosaic.verb(for: stage?.id)).font(.headline)
                    // The path changes dozens of times a second: the line keeps its
                    // height even when empty so the card doesn't twitch.
                    Text(stage?.detail.isEmpty == false ? stage!.detail : " ")
                        .font(.callout)
                        .foregroundStyle(Theme.textSecondary)
                        .truncationMode(.middle)
                }
                .lineLimit(1)
                Spacer(minLength: Theme.Space.m)
                Button("Stop", action: stop)
                    .buttonStyle(SoftButtonStyle())
                    .keyboardShortcut(.cancelAction)
                    .help("Stop the scan (Esc)")
                    .fixedSize()
            }
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                Text("\(Int((fraction * 100).rounded()))%")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(.white)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                // Stages run in parallel, so "stage N" would lie —
                // counting finished ones is more honest.
                Text("\(done) of \(total) stages done")
                    .font(.callout)
                    .foregroundStyle(Theme.textSecondary)
            }
            TickBar(segments: [TickSegment(share: min(1, max(0, fraction)), color: Theme.accent)])
                .frame(height: 14)
        }
        .card(padding: Theme.Space.l)
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Stage

private struct StageCard: View {
    var stage: ScanStage

    private var value: String {
        switch stage.state {
        case .done:    return stage.summary.isEmpty ? "Done" : stage.summary
        case .running: return "Measuring…"
        case .waiting: return "—"
        }
    }

    private var caption: String {
        switch stage.state {
        case .done:    return "done"
        case .running: return "in progress"
        case .waiting: return "queued"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(spacing: Theme.Space.m) {
                SystemIcon(name: ScanMosaic.icon(for: stage.id), fallback: stage.symbol)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(stage.title).font(.headline)
                    Text(caption).font(.callout).foregroundStyle(Theme.textSecondary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                stateMark.accessibilityHidden(true)
            }
            Text(value)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(stage.state == .done ? Theme.textPrimary : Theme.textTertiary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .contentTransition(.numericText())
                .padding(.top, Theme.Space.s)
            TickBar(segments: [TickSegment(share: stage.state == .done ? 1 : min(1, max(0, stage.fraction)),
                                           color: Theme.accent)])
                .frame(height: 14)
        }
        .card(padding: Theme.Space.l)
        .opacity(stage.state == .waiting ? 0.6 : 1)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var stateMark: some View {
        switch stage.state {
        case .done:
            Image(systemName: "checkmark")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.accent)
        case .running:
            ProgressView().controlSize(.small)
        case .waiting:
            EmptyView()
        }
    }
}
