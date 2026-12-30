import Foundation
import Observation

/// What is behind a news item: read only when the person opens it.
public struct EventDetails: Sendable, Equatable {
    public struct Commit: Sendable, Equatable {
        public let title: String, who: String?
        public init(title: String, who: String?) {
            self.title = title
            self.who = who
        }
    }
    public struct File: Sendable, Equatable {
        public let name: String, added: Int, removed: Int
        public init(name: String, added: Int, removed: Int) {
            self.name = name
            self.added = added
            self.removed = removed
        }
    }
    public enum PullState: Sendable, Equatable { case draft, open, merged, closed }

    /// The rest of the commit message, or the pull request's description.
    public var text: String?
    /// Newest first. GitHub may send fewer than `commitCount`.
    public var commits: [Commit] = []
    public var commitCount = 0
    /// Not sent for a pull request, only their number.
    public var files: [File] = []
    public var fileCount = 0
    /// GitHub lists files up to a limit: past it, the numbers are only a part.
    public var partial = false
    public var added = 0, removed = 0
    public var pull: PullState?
    /// The branch the pull request goes into.
    public var into: String?

    public init() {}
}

public protocol DetailsSource: Sendable {
    func details(of event: TeamEvent) async throws -> EventDetails
}

/// Keeps what was read about each news item while the app is open.
@MainActor @Observable
public final class DetailsReader {
    public enum State: Equatable {
        case reading
        case ready(EventDetails)
        case failed(FetchError)
    }

    /// A pull request changes after it is opened; a commit never does.
    static let fresh: TimeInterval = 60
    static let keep = 40

    private var states: [String: State] = [:]
    @ObservationIgnored private var readAt: [String: Date] = [:]
    @ObservationIgnored private var reading: Set<String> = []
    @ObservationIgnored private let source: DetailsSource

    public init(source: DetailsSource) { self.source = source }

    public func state(of event: TeamEvent) -> State { states[event.id] ?? .reading }

    public func read(_ event: TeamEvent, now: Date = .now) async {
        guard !reading.contains(event.id) else { return }
        if case .ready = states[event.id] {
            let age = now.timeIntervalSince(readAt[event.id] ?? .distantPast)
            if event.kind != .pullRequest || (0..<Self.fresh).contains(age) { return }
        } else {
            states[event.id] = .reading
        }
        reading.insert(event.id)
        defer { reading.remove(event.id) }
        // A task of its own: closing the item cancels the view's, and would leave an error nobody caused.
        let request = Task { [source] in try await source.details(of: event) }
        do {
            states[event.id] = .ready(try await request.value)
            readAt[event.id] = now
        } catch {
            // What is already on screen is better than an error.
            if case .ready = states[event.id] { return }
            states[event.id] = .failed(error as? FetchError ?? .unreachable)
        }
        if readAt.count > Self.keep, let oldest = readAt.min(by: { $0.value < $1.value })?.key {
            readAt[oldest] = nil
            states[oldest] = nil
        }
    }
}

/// A change drawn in five squares: small ones leave some empty, big ones are split by how much was added and
/// removed.
public enum ChangeSquares {
    public enum Square: Sendable, Equatable { case added, removed, empty }
    static let count = 5

    public static func of(added: Int, removed: Int) -> [Square] {
        let added = max(0, added)
        let removed = max(0, removed)
        let total = added + removed
        guard total > 0 else { return Array(repeating: .empty, count: count) }
        let filled = min(count, total)
        var green = Int((Double(filled) * Double(added) / Double(total)).rounded())
        // A few lines among many still show up.
        if added > 0 { green = max(1, green) }
        if removed > 0 { green = min(filled - 1, green) }
        return Array(repeating: .added, count: green) + Array(repeating: .removed, count: filled - green)
            + Array(repeating: .empty, count: count - filled)
    }
}

// MARK: - GitHub's answers

struct ChangedFile: Decodable, Sendable {
    let filename: String, additions: Int?, deletions: Int?
    var file: EventDetails.File { .init(name: filename, added: additions ?? 0, removed: deletions ?? 0) }
}

/// `/repos/{owner}/{repo}/commits/{sha}`
struct CommitDetailsRow: Decodable, Sendable {
    let commit: CommitRow.Commit, author: CommitRow.Author?, files: [ChangedFile]?

    var details: EventDetails {
        var all = EventDetails()
        all.text = Prose.body(ofCommit: commit.message)
        all.commits = [.init(title: Prose.title(ofCommit: commit.message), who: author?.login)]
        all.commitCount = 1
        all.fill(files ?? [])
        return all
    }
}

/// `/repos/{owner}/{repo}/compare/{before}...{after}`
struct CompareRow: Decodable, Sendable {
    let total: Int, commits: [CommitRow], files: [ChangedFile]?
    enum CodingKeys: String, CodingKey {
        case total = "total_commits"
        case commits, files
    }

    var details: EventDetails {
        var all = EventDetails()
        // The last commit is the one that names the news: its message explains the whole.
        all.text = commits.last.flatMap { Prose.body(ofCommit: $0.commit.message) }
        all.commits = commits.reversed().map {
            .init(title: Prose.title(ofCommit: $0.commit.message), who: $0.author?.login)
        }
        all.commitCount = total
        all.fill(files ?? [])
        return all
    }
}

/// `/repos/{owner}/{repo}/pulls/{number}`
struct PullDetailsRow: Decodable, Sendable {
    struct Base: Decodable, Sendable { let ref: String }
    let state: String, merged: Bool?, draft: Bool?, body: String?, base: Base
    let additions: Int?, deletions: Int?, files: Int?, commits: Int?
    enum CodingKeys: String, CodingKey {
        case state, merged, draft, body, base, additions, deletions, commits
        case files = "changed_files"
    }

    var details: EventDetails {
        var all = EventDetails()
        all.text = body.flatMap(Prose.plain)
        all.pull = merged == true ? .merged : state != "open" ? .closed : draft == true ? .draft : .open
        all.into = base.ref
        all.commitCount = commits ?? 0
        all.fileCount = files ?? 0
        all.added = additions ?? 0
        all.removed = deletions ?? 0
        return all
    }
}

extension EventDetails {
    /// How many files GitHub sends at most.
    static let fileLimit = 300

    fileprivate mutating func fill(_ rows: [ChangedFile]) {
        files = rows.map(\.file)
        fileCount = rows.count
        partial = rows.count >= Self.fileLimit
        added = files.reduce(0) { $0 + $1.added }
        removed = files.reduce(0) { $0 + $1.removed }
    }
}

/// Text people wrote on GitHub, made readable in a few lines. It is only ever shown as text.
enum Prose {
    /// The first line, or the pull request's title when the line is the one GitHub writes for a merge.
    static func title(ofCommit message: String) -> String {
        let lines = message.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        guard let first = lines.first else { return "" }
        guard let merge = first.firstMatch(of: #/^Merge pull request (#\d+) from /#), lines.count > 1 else {
            return first
        }
        return "\(lines[1]) (\(merge.1))"
    }

    /// What comes after the title, without the lines meant for tools.
    static func body(ofCommit message: String) -> String? {
        var lines = message.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        guard let first = lines.first else { return nil }
        lines.removeFirst()
        if first.hasPrefix("Merge pull request #"), let title = lines.firstIndex(where: { !$0.isEmpty }) {
            lines.removeSubrange(...title)
        }
        // A squash often repeats the title as the first line of the body.
        let name = title(ofCommit: message).replacing(#/ \(#\d+\)$/#, with: "")
        if let next = lines.firstIndex(where: { !$0.isEmpty }), lines[next] == name { lines.removeSubrange(...next) }
        return plain(unwrapped(lines).joined(separator: "\n"))
    }

    /// Commit messages break their lines at 72 columns, which would leave ragged lines in a narrow panel.
    /// Lists, headings, quotes and code keep their own lines.
    private static func unwrapped(_ lines: [Substring]) -> [String] {
        var all: [String] = []
        var joins = false
        var fenced = false
        for line in lines {
            let text = line.trimmingCharacters(in: .whitespaces)
            if text.hasPrefix("```") { fenced.toggle() }
            let isItem = text.firstMatch(of: #/^([-*•]|\d+[.)])\s/#) != nil
            let isOwn =
                fenced || text.isEmpty || text.firstMatch(of: ##/^(#{1,6}\s|[>|]|```|[A-Za-z-]+-[Bb]y: )/##) != nil
            // An indented line goes on with the item above it. Without one, it is code.
            let isCode = line.hasPrefix("    ") && !joins
            if joins, !isItem, !isOwn { all[all.count - 1] += " " + text } else { all.append(String(line)) }
            joins = !isOwn && !isCode
        }
        return all
    }

    /// Markdown without its marks, comments, trailers and extra blank lines. Nil if nothing is left.
    static func plain(_ text: String) -> String? {
        var lines: [String] = []
        var afterHeading = false
        let visible = text.replacing(#/<!--(?s:.*?)-->/#, with: "")
        for raw in visible.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            if line.firstMatch(of: #/^(?i:co-authored-by|signed-off-by):/#) != nil { continue }
            if line.hasPrefix("```") { continue }
            // Few lines fit: none is spent on the space under a heading.
            if line.isEmpty, afterHeading { continue }
            afterHeading = line.firstMatch(of: ##/^#{1,6}\s/##) != nil
            line = line.replacing(##/^#{1,6}\s+/##, with: "").replacing(#/^[-*]\s+/#, with: "• ")
            line = line.replacing("**", with: "").replacing("`", with: "")
            if line.isEmpty, lines.last?.isEmpty != false { continue }
            lines.append(line)
        }
        while lines.last?.isEmpty == true { lines.removeLast() }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }
}
