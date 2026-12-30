import BirdCore
import SwiftUI
import Translation

/// Translates an open item and says so, always with a way back to what the person wrote.
struct TranslationNote: View {
    @Environment(AppModel.self) private var model
    let id: String
    /// The texts of the item, in the order they are read.
    let texts: [String]
    @State private var pieces: [String] = []
    @State private var status: LanguageAvailability.Status?
    @State private var request: TranslationSession.Configuration?
    @State private var asked = false
    @State private var failed = false

    var body: some View {
        HStack(spacing: 6) {
            if model.translates, !pieces.isEmpty { note }
        }
        .task(id: model.translates ? texts : []) { await start() }
        .translationTask(
            request,
            action: Self.work(
                model.translator.missing(pieces), save: { [model] in model.translator.save($0, as: $1) },
                fail: { await gaveUp() }))
    }

    @ViewBuilder private var note: some View {
        let translator = model.translator
        if translator.originals.contains(id) {
            line("Texto original, em inglês", "Ver tradução") { translator.originals.remove(id) }
        } else if translator.missing(pieces).isEmpty {
            line("Traduzido do inglês pelo Mac", "Ver original") { translator.originals.insert(id) }
        } else if failed {
            line("Não deu para traduzir", "Tentar de novo") { ask() }
        } else if status == .supported, !asked {
            // macOS asks before it downloads the language.
            line("O texto está em inglês", "Traduzir") { ask() }
        } else if status == .installed || asked {
            ProgressView().controlSize(.mini)
            Text("Traduzindo…").foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func line(_ text: String, _ action: String, act: @escaping () -> Void) -> some View {
        Image(systemName: "translate").foregroundStyle(.secondary).accessibilityHidden(true)
        Text(text).foregroundStyle(.secondary)
        Button(action, action: act).buttonStyle(.plain).fontWeight(.medium).underline()
    }

    private func start() async {
        pieces = model.translates ? Translator.pieces(of: texts) : []
        guard !model.translator.missing(pieces).isEmpty else { return }
        status = await MacTranslator.status()
        if status == .installed { await renew() }
    }

    private func ask() {
        asked = true
        failed = false
        Task { await renew() }
    }

    private func renew() async {
        if request == nil { request = await MacTranslator.request() } else { request?.invalidate() }
    }

    private func gaveUp() async {
        status = await MacTranslator.status()
        asked = false
        // What is on the Mac may have changed: the next request chooses again.
        request = nil
        // Without the language, the way to go on is to accept the download.
        failed = status != .supported
    }

    /// Outside the main actor, where the session lives. Each sentence appears as soon as it is ready.
    nonisolated private static func work(
        _ pieces: [String], save: @escaping @MainActor @Sendable (String, String) -> Void,
        fail: @escaping @MainActor @Sendable () async -> Void
    ) -> (TranslationSession) async -> Void {
        { session in
            guard !pieces.isEmpty else { return }
            do {
                for try await answer in session.translate(batch: pieces.map { .init(sourceText: $0) }) {
                    await save(answer.sourceText, answer.targetText)
                }
            } catch {
                // Closing the item stops the translation: what was ready stays.
                if !Task.isCancelled { await fail() }
            }
        }
    }
}

/// macOS has two translators: a faster one, which is a download, and a better one, which comes with Apple
/// Intelligence. An app made for macOS 15 is only offered the first, even on a Mac that already has the second.
private enum MacTranslator {
    static let english = Locale.Language(identifier: "en")
    static let portuguese = Locale.Language(identifier: "pt-BR")

    static func status() async -> LanguageAvailability.Status {
        if await hasTheBetterOne() { return .installed }
        return await LanguageAvailability().status(from: english, to: portuguese)
    }

    /// On the main actor, where the view keeps it: Xcode 16 doesn't let it come from anywhere else.
    @MainActor static func request() async -> TranslationSession.Configuration {
        // Older versions of Xcode don't know there are two.
        #if compiler(>=6.3)
        if #available(macOS 26.4, *), await hasTheBetterOne() {
            return .init(source: english, target: portuguese, preferredStrategy: .highFidelity)
        }
        #endif
        return .init(source: english, target: portuguese)
    }

    private static func hasTheBetterOne() async -> Bool {
        #if compiler(>=6.3)
        if #available(macOS 26.4, *) {
            let better = LanguageAvailability(preferredStrategy: .highFidelity)
            return await better.status(from: english, to: portuguese) == .installed
        }
        #endif
        return false
    }
}

extension AppModel {
    /// The text as the open item shows it: translated, unless the person prefers the original.
    func words(_ text: String, in id: String) -> String {
        translates && !translator.originals.contains(id) ? translator.translated(text) : text
    }
}
