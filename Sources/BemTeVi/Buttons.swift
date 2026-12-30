import SwiftUI

/// How everything moves. Quick enough that the app never feels like it is waiting for an animation.
enum Motion {
    /// The pointer coming and going. Only color, so it stays with Reduce Motion.
    static let hover = Animation.easeOut(duration: 0.12)
    /// What opens, closes, slides or changes size.
    static let change = Animation.smooth(duration: seconds)
    static let seconds = 0.28

    /// Down at once, so the click never feels late, and up with a little spring.
    static func press(_ down: Bool) -> Animation {
        down ? .easeOut(duration: 0.05) : .spring(duration: 0.32, bounce: 0.4)
    }
}

extension View {
    /// Shrinks a little under the click. With Reduce Motion, only the color answers.
    func pressed(_ down: Bool, to scale: Double = 0.96) -> some View { modifier(Pressed(down: down, scale: scale)) }
}

private struct Pressed: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let down: Bool, scale: Double
    func body(content: Content) -> some View {
        content.scaleEffect(down && !reduceMotion ? scale : 1).animation(Motion.press(down), value: down)
    }
}

/// The app's button: a capsule, always the same height, that lights up under the pointer and gives under the click.
struct PillButton: ButtonStyle {
    enum Weight {
        /// The one thing to do on the page.
        case strong
        case soft
        /// Only its text, until the pointer is over it: for the ones that are always there.
        case quiet
    }
    static let height = 26.0
    var weight = Weight.soft
    /// Its name goes to the tooltip and to VoiceOver, so say it there.
    var onlyIcon = false

    func makeBody(configuration: Configuration) -> some View {
        Pill(weight: weight, onlyIcon: onlyIcon, label: configuration.label, down: configuration.isPressed)
    }

    private struct Pill<Content: View>: View {
        @Environment(\.isEnabled) private var isEnabled
        let weight: Weight, onlyIcon: Bool, label: Content, down: Bool
        @State private var hovering = false

        var body: some View {
            label
                .labelStyle(PillLabel(onlyIcon: onlyIcon))
                .font(.system(size: 12, weight: .medium)).lineLimit(1)
                .foregroundStyle(
                    weight == .strong ? Theme.ink : Theme.paper.opacity(weight == .quiet && !lit ? 0.7 : 1)
                )
                .padding(.horizontal, weight == .quiet ? 9 : 12).frame(height: PillButton.height)
                .background(Theme.paper.opacity(fill), in: .capsule)
                .contentShape(.capsule).contentShape(.focusEffect, .capsule)
                .opacity(isEnabled ? 1 : 0.4)
                .onHover { hovering = $0 }
                .animation(Motion.hover, value: hovering)
                .pressed(down)
        }

        private var lit: Bool { isEnabled && (hovering || down) }
        private var fill: Double {
            switch weight {
            case .strong: down ? 0.75 : lit ? 0.85 : 1
            case .soft: down && isEnabled ? 0.22 : lit ? 0.17 : 0.1
            case .quiet: down && isEnabled ? 0.16 : lit ? 0.1 : 0
            }
        }
    }
}

/// A symbol and its text, closer together than macOS puts them.
private struct PillLabel: LabelStyle {
    let onlyIcon: Bool

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon
            if !onlyIcon { configuration.title }
        }
    }
}

/// One of several that can be on at the same time.
struct Chip: ButtonStyle {
    let active: Bool
    func makeBody(configuration: Configuration) -> some View {
        Token(active: active, label: configuration.label, down: configuration.isPressed)
    }

    private struct Token<Content: View>: View {
        @Environment(\.isEnabled) private var isEnabled
        let active: Bool, label: Content, down: Bool
        @State private var hovering = false
        var body: some View {
            label
                .font(.system(size: 12, weight: .medium)).lineLimit(1)
                .foregroundStyle(active ? Theme.ink : Theme.paper)
                .padding(.horizontal, 11).frame(height: PillButton.height)
                .background(
                    Theme.paper.opacity(
                        active ? (hovering ? 0.85 : 1) : down ? 0.22 : hovering && isEnabled ? 0.17 : 0.1),
                    in: .capsule
                )
                .contentShape(.capsule).contentShape(.focusEffect, .capsule)
                .opacity(isEnabled ? 1 : 0.4)
                .onHover { hovering = $0 }
                .animation(Motion.hover, value: hovering)
                .animation(Motion.hover, value: active)
                .pressed(down)
        }
    }
}

/// A quiet line that leads to more, as wide as the panel.
struct RowLink: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Line(label: configuration.label, down: configuration.isPressed)
    }

    private struct Line<Content: View>: View {
        let label: Content, down: Bool
        @State private var hovering = false
        var body: some View {
            label
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.paper.opacity(hovering || down ? 1 : 0.7))
                .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                .padding(.horizontal, 8)
                .background(
                    Theme.paper.opacity(down ? 0.12 : hovering ? 0.07 : 0),
                    in: .rect(cornerRadius: 8, style: .continuous)
                )
                .contentShape(.rect)
                .padding(.horizontal, 6)
                .onHover { hovering = $0 }
                .animation(Motion.hover, value: hovering)
                .pressed(down, to: 0.985)
        }
    }
}

/// Side by side, going to the next line when there is no more room.
struct Flow: Layout {
    var spacing = 6.0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let places = arrange(subviews, width: proposal.width ?? .infinity)
        let end = places.map(\.maxY).max() ?? 0
        return CGSize(width: proposal.width ?? places.map(\.maxX).max() ?? 0, height: end)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, place) in zip(subviews, arrange(subviews, width: bounds.width)) {
            view.place(
                at: CGPoint(x: bounds.minX + place.minX, y: bounds.minY + place.minY), proposal: .init(place.size))
        }
    }

    private func arrange(_ subviews: Subviews, width: Double) -> [CGRect] {
        var next = CGPoint.zero
        var line = 0.0
        return subviews.map { view in
            var size = view.sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            if next.x > 0, next.x + size.width > width { next = CGPoint(x: 0, y: next.y + line + spacing) }
            if next.x == 0 { line = 0 }
            let place = CGRect(origin: next, size: size)
            line = max(line, size.height)
            next.x += size.width + spacing
            return place
        }
    }
}

/// A round button with only a symbol. It stays lit while what it opens is showing.
struct IconButton: View {
    let title: String, symbol: String
    var active = false
    let action: () -> Void

    var body: some View {
        Button(title, systemImage: symbol, action: action)
            .labelStyle(.iconOnly).buttonStyle(Round(active: active)).help(title)
    }

    private struct Round: ButtonStyle {
        let active: Bool
        func makeBody(configuration: Configuration) -> some View {
            Disc(active: active, label: configuration.label, down: configuration.isPressed)
        }
    }

    private struct Disc<Content: View>: View {
        let active: Bool, label: Content, down: Bool
        @State private var hovering = false
        var body: some View {
            label
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.paper.opacity(active || hovering ? 1 : 0.7))
                .frame(width: PillButton.height, height: PillButton.height)
                .background(Theme.paper.opacity(down ? 0.22 : active ? 0.15 : hovering ? 0.1 : 0), in: .circle)
                .contentShape(.circle).contentShape(.focusEffect, .circle)
                .onHover { hovering = $0 }
                .animation(Motion.hover, value: hovering)
                .animation(Motion.hover, value: active)
                .pressed(down, to: 0.88)
        }
    }
}

/// Words that open a page.
struct LinkButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Words(label: configuration.label, down: configuration.isPressed)
    }

    private struct Words<Content: View>: View {
        let label: Content, down: Bool
        @State private var hovering = false
        var body: some View {
            label.underline(hovering).opacity(down ? 0.6 : 1).contentShape(.rect)
                .pointerStyle(.link).onHover { hovering = $0 }
        }
    }
}

/// A few choices side by side in a capsule. The contrast color slides to the picked one.
struct CapsuleChoice<Value: Hashable>: View {
    let title: String, choices: [Value]
    @Binding var selection: Value
    let label: (Value) -> String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var space

    var body: some View {
        HStack(spacing: 2) {
            ForEach(choices, id: \.self) { choice in
                let active = selection == choice
                Button {
                    selection = choice
                } label: {
                    Text(label(choice))
                }
                .buttonStyle(Choice(active: active, space: space))
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: selection)
        .fixedSize()
        .padding(2)
        .background(Theme.paper.opacity(0.07), in: .capsule)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }

    private struct Choice: ButtonStyle {
        let active: Bool, space: Namespace.ID
        func makeBody(configuration: Configuration) -> some View {
            Segment(active: active, space: space, label: configuration.label, down: configuration.isPressed)
        }
    }

    private struct Segment<Content: View>: View {
        let active: Bool, space: Namespace.ID, label: Content, down: Bool
        @State private var hovering = false
        var body: some View {
            label
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(active ? Theme.ink : Theme.paper.opacity(hovering ? 1 : 0.75))
                .padding(.horizontal, 11).frame(height: PillButton.height - 4)
                .background {
                    if active {
                        Capsule().fill(Theme.paper).matchedGeometryEffect(id: "picked", in: space)
                    } else {
                        Capsule().fill(Theme.paper.opacity(down ? 0.14 : hovering ? 0.08 : 0))
                            .animation(Motion.hover, value: hovering)
                    }
                }
                .contentShape(.capsule).contentShape(.focusEffect, .capsule)
                .onHover { hovering = $0 }
                .pressed(down && !active)
        }
    }
}

/// A switch in the contrast color when on and gray when off. The knob stretches under the click, as if held.
struct ContrastSwitch: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        Button("") { isOn.toggle() }
            .buttonStyle(Track(isOn: isOn))
            // VoiceOver reads and works it as a switch.
            .accessibilityLabel(title)
            .accessibilityAddTraits(.isToggle)
            .accessibilityValue(isOn ? "Ligado" : "Desligado")
    }

    private struct Track: ButtonStyle {
        let isOn: Bool
        func makeBody(configuration: Configuration) -> some View { Rail(isOn: isOn, down: configuration.isPressed) }
    }

    private struct Rail: View {
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        let isOn: Bool, down: Bool
        @State private var hovering = false
        private static let restingKnob = Theme.adaptive(dark: 0xD4D4D4, light: 0xFFFFFF)

        var body: some View {
            Capsule()
                .fill(isOn ? Theme.ink : Self.restingKnob)
                .frame(width: down && !reduceMotion ? 22 : 18, height: 18)
                .padding(2)
                .frame(width: 38, alignment: isOn ? .trailing : .leading)
                .background(Theme.paper.opacity(isOn ? (lit ? 0.88 : 1) : lit ? 0.28 : 0.2), in: .capsule)
                .contentShape(.capsule).contentShape(.focusEffect, .capsule)
                .opacity(isEnabled ? 1 : 0.4)
                .onHover { hovering = $0 }
                .animation(Motion.hover, value: hovering)
                .animation(reduceMotion ? nil : .snappy(duration: 0.22, extraBounce: 0.08), value: isOn)
                .animation(reduceMotion ? nil : .snappy(duration: 0.15), value: down)
        }

        private var lit: Bool { isEnabled && hovering }
    }
}
