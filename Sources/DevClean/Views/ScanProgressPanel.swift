import SwiftUI

/// What exactly is happening during a scan. The first run says honestly
/// that it measures everything from scratch — otherwise the wait looks like a hang.
struct ScanProgressPanel: View {
    @EnvironmentObject private var model: AppModel
    @State private var elapsed: TimeInterval = 0

    private let timer = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(spacing: Theme.Space.m - 2) {
                ProgressView().controlSize(.small)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Measuring what takes up disk space")
                        .font(Theme.Typo.section)
                        .foregroundStyle(Theme.textPrimary)
                    Text(model.hasScannedOnce
                         ? "A repeat pass takes sizes from the cache, so it's quick"
                         : "The first time everything is measured from scratch: usually 10–20 seconds, longer for large folders")
                        .font(Theme.Typo.secondary)
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Text(String(format: "%.0f s", elapsed))
                    .font(Theme.Typo.metric(13))
                    .foregroundStyle(Theme.textTertiary)
                    .monospacedDigit()
            }

            ProgressView(value: model.overallFraction)
                .progressViewStyle(.linear)
                .tint(Theme.accent)
                .animation(Theme.Motion.gentle, value: model.overallFraction)

            VStack(spacing: Theme.Space.s) {
                ForEach(model.stages) { stage in
                    stageRow(stage)
                        .animation(Theme.Motion.snappy, value: stage.state)
                }
            }

            Text("Stages run in parallel — each section opens as soon as its own stage finishes.")
                .font(Theme.Typo.caption)
                .foregroundStyle(Theme.textTertiary)
        }
        .card(padding: Theme.Space.l)
        .onReceive(timer) { _ in elapsed = model.scanElapsed }
    }

    private func stageRow(_ stage: ScanStage) -> some View {
        HStack(spacing: Theme.Space.m - 2) {
            ZStack {
                Circle()
                    .fill(color(for: stage).opacity(stage.state == .waiting ? 0.08 : 0.16))
                    .frame(width: 26, height: 26)
                switch stage.state {
                // Glyph inside a 26pt circle: at 10pt it read as a dot.
                case .done:
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Theme.good)
                case .running:
                    Image(systemName: stage.symbol)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                case .waiting:
                    Image(systemName: stage.symbol)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textTertiary)
                }
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(stage.title)
                    .font(Theme.Typo.body.weight(stage.state == .running ? .semibold : .regular))
                    .foregroundStyle(stage.state == .waiting ? Theme.textTertiary : Theme.textPrimary)
                Text(stage.state == .done ? stage.summary
                     : (stage.detail.isEmpty ? "queued" : stage.detail))
                    .font(Theme.Typo.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer()

            if stage.state == .running {
                ProgressView(value: stage.fraction)
                    .progressViewStyle(.linear)
                    .tint(Theme.accent)
                    .frame(width: 90)
                    .transition(.opacity)
            }
        }
    }

    private func color(for stage: ScanStage) -> Color {
        switch stage.state {
        case .done: return Theme.good
        case .running: return Theme.accent
        case .waiting: return Theme.textTertiary
        }
    }
}

/// Waiting state for sections that are computed on demand.
struct LoadingPanel: View {
    var title: String
    var detail: String
    var hint: String
    var symbol: String

    var body: some View {
        VStack(spacing: Theme.Space.m) {
            // The same glass medal as the empty state: waiting and
            // "nothing found" take the same spot and should look like
            // two states of one screen, not two different screens.
            ZStack {
                Circle().fill(Color.white.opacity(0.08))
                Circle().fill(Theme.card)
                Circle().strokeBorder(Theme.stroke, lineWidth: 1)
                Image(systemName: symbol)
                    .font(.system(size: 24, weight: .regular))
                    .foregroundStyle(Theme.accent)
            }
            .frame(width: 64, height: 64)
            .glow(Theme.accent, radius: 16, opacity: 0.32)
            .padding(.bottom, Theme.Space.xs)

            Text(title)
                .font(Theme.Typo.section)
                .foregroundStyle(Theme.textPrimary)
            ProgressView()
                .progressViewStyle(.linear)
                .tint(Theme.accent)
                .frame(width: 220)
            Text(detail.isEmpty ? "…" : detail)
                .font(Theme.Typo.secondary)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
            Text(hint)
                .font(Theme.Typo.caption)
                .foregroundStyle(Theme.textTertiary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(Theme.Space.xxl)
    }
}
