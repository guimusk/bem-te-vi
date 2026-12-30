import BirdKit
import SwiftUI

/// The choice of CI style, with each one really working: the sample uses the same drawing as the icon.
struct BarStylePicker: View {
    @Binding var selection: BarStyle
    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // The rail is the widest, so it gets a line of its own.
            BarStyleCard(style: .rail, selection: $selection)
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(BarStyle.allCases.filter { $0 != .rail }) { style in
                    BarStyleCard(style: style, selection: $selection)
                }
            }
            // Room for the longest text is set aside, so the page doesn't move with each choice.
            ZStack(alignment: .topLeading) {
                ForEach(BarStyle.allCases) { style in
                    Text(style.summary).opacity(style == selection ? 1 : 0).accessibilityHidden(true)
                }
            }
            .font(.system(size: 11.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, SettingsGroup<EmptyView>.inset)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("CI na barra de menus")
    }
}

private struct BarStyleCard: View {
    let style: BarStyle
    @Binding var selection: BarStyle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @Environment(\.controlActiveState) private var window
    @State private var opened = Date.now
    @State private var hovering = false

    private var chosen: Bool { style == selection }
    /// Only the chosen one and the one under the pointer, and only in the window in use: five moving at once kept
    /// the processor busy for as long as the page was open.
    private var moves: Bool { (chosen || hovering) && window == .key && !reduceMotion }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 12, style: .continuous) }

    var body: some View {
        Button {
            selection = style
        } label: {
            VStack(spacing: 10) {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: !moves)) { time in
                    sample(BarDemo.frame(style, at: time.date.timeIntervalSince(opened), calm: !moves))
                }
                .frame(height: 26)
                HStack(spacing: 5) {
                    Text(style.name).font(.system(size: 13, weight: chosen ? .semibold : .medium))
                    if chosen { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)) }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 18).padding(.bottom, 13)
            .background(Theme.paper.opacity(chosen ? 0.1 : hovering ? 0.08 : 0.05), in: shape)
            .overlay { shape.strokeBorder(Theme.paper.opacity(chosen ? 0.9 : 0), lineWidth: 1.5) }
            .contentShape(shape)
        }
        .buttonStyle(CardPress())
        .onHover { hovering = $0 }
        // From the moment the first one starts: the lap opens with the bird alone.
        .onChange(of: moves) { if moves { opened = .now.addingTimeInterval(-0.8) } }
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: chosen)
        .animation(Motion.hover, value: hovering)
        .help(style.summary)
        .accessibilityLabel(style.name)
        .accessibilityHint(style.summary)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private func sample(_ frame: BarFrame) -> some View {
        Canvas { context, size in
            // Centered by the widest moment: the bird stays in the same place from start to end.
            context.translateBy(x: (size.width - Self.widths[style]!) / 2, y: 0)
            context.withCGContext {
                BarDrawing.draw(frame, in: $0, height: size.height, palette: .colors(dark: scheme == .dark))
            }
        }
    }

    private static let widths = Dictionary(
        uniqueKeysWithValues: BarStyle.allCases.map { ($0, BarDemo.widest($0, height: 26)) })
}

struct CardPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.pressed(configuration.isPressed, to: 0.97)
    }
}
