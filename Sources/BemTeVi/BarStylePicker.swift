import BirdKit
import SwiftUI

/// The choice of CI style, with each one really working: the sample uses the same drawing as the icon.
struct BarStylePicker: View {
    @Binding var selection: BarStyle
    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("CI na barra de menus").font(.caption.weight(.medium)).foregroundStyle(.secondary)
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(BarStyle.allCases) { style in BarStyleCard(style: style, selection: $selection) }
            }
            // Room for the longest text is set aside, so the panel doesn't change height with each choice.
            ZStack(alignment: .topLeading) {
                ForEach(BarStyle.allCases) { style in
                    Text(style.summary).opacity(style == selection ? 1 : 0).accessibilityHidden(true)
                }
            }
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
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
    @State private var opened = Date.now
    @State private var hovering = false

    private var chosen: Bool { style == selection }

    var body: some View {
        Button {
            selection = style
        } label: {
            VStack(spacing: 6) {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { time in
                    sample(BarDemo.frame(style, at: time.date.timeIntervalSince(opened), calm: reduceMotion))
                }
                .frame(height: 26)
                HStack(spacing: 4) {
                    Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(chosen ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                        .contentTransition(.symbolEffect(.replace))
                    Text(style.name)
                }
                .font(.callout)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background(.primary.opacity(chosen ? 0.09 : hovering ? 0.07 : 0.04), in: .rect(cornerRadius: 9))
            .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(.tint, lineWidth: 1.5).opacity(chosen ? 1 : 0) }
            .contentShape(.rect(cornerRadius: 9))
        }
        .buttonStyle(CardPress())
        .onHover { hovering = $0 }
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: chosen)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovering)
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

private struct CardPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.4), value: configuration.isPressed)
    }
}
