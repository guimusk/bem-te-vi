import Foundation

/// What "Copiar" puts on the clipboard about a pull request or a merge: enough for a teammate to know what it is.
public enum Clip {
    /// A chat message, not the whole description.
    static let limit = 320

    /// Commits have no page of their own worth passing on.
    public static func offers(_ event: TeamEvent) -> Bool { event.kind == .pullRequest || event.kind == .merge }

    /// The pull request's page. A merge carries its number at the end of the title: `Login novo (#12)`.
    public static func link(_ event: TeamEvent) -> URL {
        guard event.kind == .merge, let number = event.title?.firstMatch(of: #/ \(#(\d+)\)$/#)?.1 else {
            return event.url
        }
        return URL(string: "https://github.com/\(event.repo)/pull/\(number)") ?? event.url
    }

    /// The details may still be on their way: what is known already goes without them.
    public static func note(_ event: TeamEvent, _ details: EventDetails?) -> String {
        let verb = event.kind == .merge ? "fez merge" : "abriu"
        let who = "\(event.who) \(verb) em \(event.shortRepo)"
        return [
            event.title ?? event.branch, [who, details.flatMap(size)].compactMap { $0 }.joined(separator: ", "),
            details?.text.map(short), link(event).absoluteString,
        ].compactMap { $0 }.joined(separator: "\n")
    }

    private static func size(_ details: EventDetails) -> String? {
        guard details.fileCount > 0 else { return nil }
        let files = Words.count(details.fileCount, "arquivo", "arquivos")
        return "+\(details.added) −\(details.removed) em \(details.partial ? "mais de " : "")\(files)"
    }

    /// Whole lines while they fit. A first line too long for that is cut between words.
    private static func short(_ text: String) -> String {
        let lines = text.split(whereSeparator: \.isNewline)
        var kept = ""
        for line in lines {
            guard kept.count + line.count < limit else { break }
            kept += (kept.isEmpty ? "" : "\n") + line
        }
        guard kept.isEmpty, let first = lines.first else { return kept }
        let start = first.prefix(limit)
        return (start.lastIndex(of: " ").map { start[..<$0] } ?? start) + "…"
    }
}
