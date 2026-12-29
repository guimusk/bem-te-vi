import AppKit
import SwiftUI

/// The look of the settings, shared with Keys (github.com/guimusk/keys): near-black and off-white, the system font and
/// controls shaped like pills. What stands out does it by contrast, in the color of the text.
enum Theme {
    static let ink = adaptive(dark: 0x0D0D0D, light: 0xFAFAFA)
    /// The sidebar, a step apart from the background.
    static let sidebar = adaptive(dark: 0x1B1B1C, light: 0xEFEFF0)
    static let paper = adaptive(dark: 0xFAFAFA, light: 0x0D0D0D)
    /// Texts that explain. Still readable on a card in both looks.
    static let muted = paper.opacity(0.6)
    static let surface = paper.opacity(0.05)
    static let hairline = paper.opacity(0.1)

    static func adaptive(dark: UInt32, light: UInt32) -> Color {
        Color(
            nsColor: NSColor(name: nil) { look in
                let hex = look.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
                func part(_ shift: UInt32) -> CGFloat { CGFloat((hex >> shift) & 0xFF) / 255 }
                return NSColor(srgbRed: part(16), green: part(8), blue: part(0), alpha: 1)
            })
    }
}

/// Light, dark or whatever the Mac is using. The menu bar icon follows the menu bar, never this.
enum Look: String, CaseIterable {
    case system, light, dark

    var title: String {
        switch self {
        case .system: "Sistema"
        case .light: "Claro"
        case .dark: "Escuro"
        }
    }

    var appearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

struct PillButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Theme.paper)
            .padding(.horizontal, 12).padding(.vertical, 5)
            .background(Theme.paper.opacity(0.12), in: .capsule)
            .contentShape(.capsule)
            .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.7 : 1)
    }
}

/// A round button with only a symbol. It lights up under the pointer, and stays lit while what it opens is showing.
struct IconButton: View {
    let title: String, symbol: String
    var active = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.paper.opacity(active || hovering ? 0.95 : 0.7))
                .frame(width: 26, height: 26)
                .background(Theme.paper.opacity(active ? 0.14 : hovering ? 0.1 : 0), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(title)
        .accessibilityLabel(title)
    }
}

/// A few choices side by side in a capsule, the picked one in the contrast color.
struct CapsuleChoice<Value: Hashable>: View {
    let title: String, choices: [Value]
    @Binding var selection: Value
    let label: (Value) -> String

    var body: some View {
        HStack(spacing: 2) {
            ForEach(choices, id: \.self) { choice in
                let active = selection == choice
                Button {
                    selection = choice
                } label: {
                    Text(label(choice))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(active ? Theme.ink : Theme.paper)
                        .padding(.horizontal, 11).frame(height: 22)
                        .background(active ? Theme.paper : .clear, in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .fixedSize()
        .padding(2)
        .background(Theme.paper.opacity(0.07), in: .capsule)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

/// A switch in the contrast color when on and gray when off.
struct ContrastSwitch: View {
    let title: String
    @Binding var isOn: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let restingKnob = Theme.adaptive(dark: 0xD4D4D4, light: 0xFFFFFF)

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            Circle()
                .fill(isOn ? Theme.ink : Self.restingKnob)
                .frame(width: 18, height: 18)
                .padding(2)
                .frame(width: 38, alignment: isOn ? .trailing : .leading)
                .background(isOn ? Theme.paper : Theme.paper.opacity(0.2), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.45)
        .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: isOn)
        // VoiceOver reads and works it as a switch.
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(isOn ? "Ligado" : "Desligado")
    }
}
