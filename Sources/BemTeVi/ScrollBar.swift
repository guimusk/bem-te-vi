import SwiftUI

extension View {
    /// The app's scroll bar: thin and in the color of the text, stronger under the pointer. With a mouse plugged in,
    /// macOS would put its wide gray one here. `shown` holds it back while what scrolls is still changing size.
    func slimScrollBar(shown: Bool = true) -> some View { modifier(SlimScrollBar(shown: shown)) }
}

private struct SlimScrollBar: ViewModifier {
    private struct Extent: Equatable {
        var offset = 0.0, content = 0.0, room = 0.0
        /// How far it scrolls.
        var hidden: Double { max(0, content - room) }
    }
    private static let width = 4.0, inset = 2.0

    let shown: Bool
    @State private var extent = Extent()
    @State private var position = ScrollPosition()
    @State private var over = false
    @State private var overBar = false
    /// Where the content was when the drag began.
    @State private var grabbed: Double?

    func body(content: Content) -> some View {
        content
            .scrollIndicators(.never)
            .scrollPosition($position)
            .onScrollGeometryChange(for: Extent.self) {
                Extent(
                    offset: $0.contentOffset.y + $0.contentInsets.top, content: $0.contentSize.height,
                    room: $0.containerSize.height)
            } action: {
                extent = $1
            }
            .overlay(alignment: .topTrailing) { if shown, extent.hidden > 1 { bar } }
            .onHover { over = $0 }
    }

    private var bar: some View {
        let track = extent.room - Self.inset * 2
        let height = min(track, max(28, track * extent.room / extent.content))
        let travel = track - height
        let held = grabbed != nil
        return Capsule()
            .fill(Theme.paper.opacity(held ? 0.5 : overBar ? 0.4 : over ? 0.26 : 0.14))
            .frame(width: Self.width, height: height)
            // Easier to grab than it looks.
            .padding(.leading, 6).padding(.trailing, Self.inset)
            .contentShape(.rect)
            .onHover { overBar = $0 }
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .onChanged { drag in
                        let start = grabbed ?? extent.offset
                        grabbed = start
                        guard travel > 0 else { return }
                        let next = start + drag.translation.height * extent.hidden / travel
                        position.scrollTo(y: min(max(0, next), extent.hidden))
                    }
                    .onEnded { _ in grabbed = nil }
            )
            .animation(Motion.hover, value: over)
            .animation(Motion.hover, value: overBar)
            .offset(y: Self.inset + travel * min(max(0, extent.offset / extent.hidden), 1))
            .accessibilityHidden(true)
    }
}
