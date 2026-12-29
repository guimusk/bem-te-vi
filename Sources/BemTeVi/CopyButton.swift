import AppKit
import SwiftUI

/// Copies a pull request to pass on. While ⌥ is held, only its link.
struct CopyButton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let text: (_ onlyLink: Bool) -> String
    @State private var onlyLink = false
    /// How many times it was copied: each one restarts the time the answer stays on.
    @State private var copies = 0
    @State private var done = false

    var body: some View {
        Button {
            copy(onlyLink: NSEvent.modifierFlags.contains(.option))
        } label: {
            // As wide as its longest name, so the button keeps its size when the name changes.
            ZStack {
                ForEach(["Copiar", "Só o link", "Copiado"], id: \.self) { name in
                    Label(name, systemImage: "doc.on.doc").hidden()
                }
                Label {
                    Text(title).id(title).transition(reduceMotion ? AnyTransition.opacity : AnyTransition(.blurReplace))
                } icon: {
                    Image(systemName: done ? "checkmark" : onlyLink ? "link" : "doc.on.doc")
                        .foregroundStyle(done ? AnyShapeStyle(.green) : AnyShapeStyle(.foreground))
                        .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                        .frame(width: 12, height: 12)
                }
            }
        }
        .animation(reduceMotion ? nil : Motion.change, value: title)
        .help("Copia o título, o resumo e o link. Com ⌥, só o link")
        .accessibilityLabel(title)
        .accessibilityAction(named: "Copiar só o link") { copy(onlyLink: true) }
        .onModifierKeysChanged(mask: .option) { _, now in onlyLink = now.contains(.option) }
        .task(id: copies) {
            guard copies > 0 else { return }
            done = true
            AccessibilityNotification.Announcement("Copiado").post()
            // Interrupted by a new copy: its own task turns it off.
            if (try? await Task.sleep(for: .seconds(1.8))) != nil { done = false }
        }
    }

    private var title: String { done ? "Copiado" : onlyLink ? "Só o link" : "Copiar" }

    private func copy(onlyLink: Bool) {
        NSPasteboard.general.clearContents()
        if NSPasteboard.general.setString(text(onlyLink), forType: .string) { copies += 1 }
    }
}

/// GitHub's own mark, from its Octicons.
struct GitHubMark: View {
    private static let image: NSImage? = {
        let image = Bundle.main.url(forResource: "github", withExtension: "svg").flatMap(NSImage.init(contentsOf:))
        image?.isTemplate = true
        return image
    }()

    var body: some View {
        if let image = Self.image {
            Image(nsImage: image).resizable().frame(width: 12, height: 12).accessibilityHidden(true)
        }
    }
}
