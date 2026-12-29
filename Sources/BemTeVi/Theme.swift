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
