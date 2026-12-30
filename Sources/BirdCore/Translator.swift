import Foundation
import NaturalLanguage
import Observation

/// What was translated while the app is open. The Mac does the translation; this decides what is worth
/// asking for and puts the answers back in their places.
@MainActor @Observable
public final class Translator {
    /// The panel cuts a long text: what comes after that would be translated for nobody.
    static let lines = 9
    static let keep = 600

    /// The items the person asked to see as they were written.
    public var originals: Set<String> = []
    private var done: [String: String] = [:]
    @ObservationIgnored private var order: [String] = []

    public init() {}

    /// The English sentences of these texts, each one once, in the order they are read.
    public static func pieces(of texts: [String]) -> [String] {
        var seen: Set<String> = []
        return texts.flatMap { text in
            text.split(whereSeparator: \.isNewline).prefix(lines).map { cut($0).words }.filter(isEnglish)
        }
        .filter { seen.insert($0).inserted }
    }

    public func missing(_ pieces: [String]) -> [String] { pieces.filter { done[$0] == nil } }

    public func save(_ piece: String, as translation: String) {
        let clean = translation.trimmingCharacters(in: .whitespacesAndNewlines)
        if done[piece] == nil { order.append(piece) }
        // An empty answer would erase the sentence, and leaving it out would ask for it forever.
        done[piece] = clean.isEmpty ? piece : clean
        if order.count > Self.keep { done[order.removeFirst()] = nil }
    }

    /// The text with the sentences that are ready. The others stay as they are.
    public func translated(_ text: String) -> String {
        text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map { line in
            let parts = Self.cut(line)
            guard let words = done[parts.words] else { return String(line) }
            return parts.before + words + parts.after
        }
        .joined(separator: "\n")
    }

    /// Sets apart what a translation would spoil: the mark of a list, `fix(cart): ` and ` (#12)`.
    static func cut(_ line: Substring) -> (before: String, words: String, after: String) {
        let start =
            #/^\s*(?:[•*-]\s+|\d+[.)]\s+)?(?:(?:feat|fix|docs|style|refactor|perf|test|build|ci|chore|revert)(?:\([^)]*\))?!?:\s+)?/#
        let before = line.prefixMatch(of: start)?.output ?? ""
        let rest = line.dropFirst(before.count)
        let after = rest.firstMatch(of: #/\s*(?:\(#\d+\)\s*)*$/#)?.output ?? ""
        return (String(before), String(rest.dropLast(after.count)), String(after))
    }

    /// A single word says too little to tell: it is often a name.
    static func isEnglish(_ text: String) -> Bool {
        guard text.contains(#/[A-Za-z]{2,}\S*\s+\S/#) else { return false }
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = [.english, .portuguese]
        recognizer.processString(text)
        return recognizer.languageHypotheses(withMaximum: 2)[.english, default: 0] > 0.7
    }
}
