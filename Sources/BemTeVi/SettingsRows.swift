import SwiftUI

/// Settings that belong together: a quiet title, a card with a hairline between its rows and an optional note under it.
struct SettingsGroup<Content: View>: View {
    /// From the edge of a card to its text, which the titles and notes outside it line up with.
    static var inset: Double { 12 }
    let title: String?, note: String?
    @ViewBuilder let content: Content

    init(_ title: String? = nil, note: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.note = note
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let title { SettingsHeading(title) }
            VStack(spacing: 0) {
                Group(subviews: content) { rows in
                    ForEach(rows) { row in
                        if row.id != rows.first?.id { Hairline() }
                        row
                    }
                }
            }
            .padding(.horizontal, Self.inset)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: .rect(cornerRadius: 12, style: .continuous))
            if let note { SettingsNote(note) }
        }
    }
}

struct Hairline: View {
    var body: some View { Rectangle().fill(Theme.hairline).frame(height: 1) }
}

struct SettingsHeading: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.muted)
            .padding(.horizontal, SettingsGroup<EmptyView>.inset)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Small print under a card.
struct SettingsNote: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.system(size: 11.5)).foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, SettingsGroup<EmptyView>.inset)
    }
}

/// One setting: its name and what it does on the left, its control against the right edge.
struct SettingsRow<Control: View>: View {
    let title: String, detail: String?
    @ViewBuilder let control: Control
    @Environment(\.isEnabled) private var isEnabled

    init(_ title: String, detail: String? = nil, @ViewBuilder control: () -> Control) {
        self.title = title
        self.detail = detail
        self.control = control()
    }

    var body: some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13))
                if let detail { Text(detail).font(.system(size: 11.5)).foregroundStyle(Theme.muted) }
            }
            .opacity(isEnabled ? 1 : 0.45)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            control.buttonStyle(PillButton()).fixedSize()
        }
        .frame(minHeight: 26)
        .padding(.vertical, 9)
    }
}

extension SettingsRow where Control == EmptyView {
    init(_ title: String, detail: String? = nil) { self.init(title, detail: detail) { EmptyView() } }
}

struct SettingsSwitch: View {
    let title: String, detail: String?
    @Binding var isOn: Bool

    init(_ title: String, detail: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.detail = detail
        _isOn = isOn
    }

    var body: some View {
        SettingsRow(title, detail: detail) { ContrastSwitch(title: title, isOn: $isOn) }
    }
}
