import SwiftUI

private struct SnapshotModeKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Turned on only for offscreen rendering through `--snapshot`.
    var isSnapshotRendering: Bool {
        get { self[SnapshotModeKey.self] }
        set { self[SnapshotModeKey.self] = newValue }
    }
}

/// A regular `ScrollView` that unfolds into a stack for offscreen rendering.
/// `ImageRenderer` doesn't lay out scroll content — without this any
/// section with a list would end up empty in the PNG.
struct AdaptiveScrollView<Content: View>: View {
    @Environment(\.isSnapshotRendering) private var isSnapshot

    private let axis: Axis.Set
    private let showsIndicators: Bool
    private let content: Content

    init(_ axis: Axis.Set = .vertical,
         showsIndicators: Bool = true,
         @ViewBuilder content: () -> Content) {
        self.axis = axis
        self.showsIndicators = showsIndicators
        self.content = content()
    }

    var body: some View {
        if isSnapshot {
            // Unfold into a stack along the same axis: otherwise the snapshot gets
            // empty space where the screen has content, and checking
            // the layout from a snapshot is impossible.
            if axis == .horizontal {
                HStack(spacing: 0) {
                    content
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                // Clip to the container width: on screen the scroll view clips
                // too, and without this the snapshot would show content
                // overlapping neighboring elements that isn't there.
                .clipped()
            } else {
                VStack(spacing: 0) {
                    content
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        } else {
            ScrollView(axis, showsIndicators: showsIndicators) { content }
        }
    }
}
