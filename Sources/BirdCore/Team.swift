import Foundation

/// Something someone pushed to GitHub.
public struct TeamEvent: Sendable, Equatable, Identifiable {
    public enum Kind: Sendable, Equatable { case push, forcePush, branch, merge, pullRequest }

    public let id: String, repo: String, who: String, kind: Kind, date: Date
    public let branch: String
    /// The last commit, if there is one: used to fetch the title.
    public let commit: String?
    /// Where the branch was before, if the new commits simply follow it.
    public let before: String?
    public var title: String?
    public let url: URL

    public init(
        id: String, repo: String, who: String, kind: Kind, date: Date, branch: String, commit: String?,
        before: String? = nil, title: String? = nil, url: URL
    ) {
        self.id = id
        self.repo = repo
        self.who = who
        self.kind = kind
        self.date = date
        self.branch = branch
        self.commit = commit
        self.before = before
        self.title = title
        self.url = url
    }

    /// Identifies the work: the same person, on the same branch.
    public var work: String { "\(repo)|\(branch)|\(who)" }
    public var shortRepo: String { repo.split(separator: "/").last.map(String.init) ?? repo }
    public var action: String {
        switch kind {
        case .push: "subiu commit"
        case .forcePush: "refez a branch"
        case .branch: "subiu uma branch nova"
        case .merge: "fez merge"
        case .pullRequest: "abriu um PR"
        }
    }
}

/// A row of `/repos/{owner}/{repo}/activity`.
struct ActivityRow: Decodable, Sendable {
    struct Actor: Decodable, Sendable { let login: String, type: String? }
    let id: Int64, before: String?, after: String, ref: String, timestamp: Date, type: String, actor: Actor?
    enum CodingKeys: String, CodingKey {
        case id, before, after, ref, timestamp
        case type = "activity_type"
        case actor
    }

    func event(repo: String) -> TeamEvent? {
        guard let actor, ref.hasPrefix("refs/heads/") else { return nil }
        // A GitHub bot signs the queue's merges, but the news belongs to the team.
        let queue = type == "merge_queue_merge"
        guard queue || !Team.isBot(actor.login, type: actor.type) else { return nil }
        let branch = String(ref.dropFirst("refs/heads/".count))
        // GitHub's merge queue: the real merge shows up later, on the main branch.
        guard !branch.hasPrefix("gh-readonly-queue/") else { return nil }
        let kind: TeamEvent.Kind
        switch type {
        case "push": kind = .push
        case "force_push": kind = .forcePush
        case "branch_creation": kind = .branch
        case "pr_merge", "merge_queue_merge": kind = .merge
        default: return nil  // deleting a branch is no news to anyone
        }
        guard let url = URL(string: "https://github.com/\(repo)/commit/\(after)") else { return nil }
        return TeamEvent(
            id: "a\(id)", repo: repo, who: queue ? "Fila de merge" : actor.login, kind: kind, date: timestamp,
            branch: branch, commit: after, before: kind == .push || kind == .merge ? before : nil, url: url)
    }
}

struct PullRow: Decodable, Sendable {
    struct User: Decodable, Sendable { let login: String, type: String? }
    struct Head: Decodable, Sendable { let ref: String }
    let id: Int64, title: String, createdAt: Date, url: URL, user: User?, head: Head
    enum CodingKeys: String, CodingKey {
        case id, title
        case createdAt = "created_at"
        case url = "html_url"
        case user, head
    }

    func event(repo: String) -> TeamEvent? {
        guard let user, !Team.isBot(user.login, type: user.type) else { return nil }
        return TeamEvent(
            id: "p\(id)", repo: repo, who: user.login, kind: .pullRequest, date: createdAt,
            branch: head.ref, commit: nil, title: title, url: url)
    }
}

struct CommitRow: Decodable, Sendable {
    struct Commit: Decodable, Sendable { let message: String }
    struct Author: Decodable, Sendable { let login: String? }
    let commit: Commit, author: Author?
}

struct UserRow: Decodable, Sendable { let login: String }

public protocol TeamSource: Sendable {
    func me() async throws -> String
    func activity(repo: String, etag: String?) async throws -> Reply<[TeamEvent]>
    func pulls(repo: String, etag: String?) async throws -> Reply<[TeamEvent]>
    /// The first line of the commit message. With `by`, only if that person wrote the commit.
    func title(repo: String, commit: String, by who: String?) async throws -> String?
}

public enum Team {
    public static let interval: TimeInterval = 60
    static let savingInterval: TimeInterval = 180
    /// After the Mac sleeps or goes offline, news older than this joins the list silently.
    static let fresh: TimeInterval = 600
    public static let keep = 30
    /// How many news items the panel shows.
    public static let shown = 4

    static func isBot(_ login: String, type: String?) -> Bool {
        type == "Bot" || login.hasSuffix("[bot]") || login == "web-flow"
    }

    /// Joins consecutive steps of the same work: pushing a branch and opening its PR become one item.
    /// Merges are never joined, because each one is work that ended. Returns oldest first.
    public static func digest(_ events: [TeamEvent]) -> [TeamEvent] {
        func weight(_ e: TeamEvent) -> Int { e.kind == .pullRequest ? 2 : e.kind == .branch ? 1 : 0 }
        var kept: [TeamEvent] = []
        for event in events.sorted(by: { $0.date < $1.date }) {
            if event.kind != .merge,
                let i = kept.lastIndex(where: {
                    $0.kind != .merge && $0.work == event.work && event.date.timeIntervalSince($0.date) < fresh
                })
            {
                if weight(event) >= weight(kept[i]) { kept[i] = event }
            } else {
                kept.append(event)
            }
        }
        return kept.sorted { $0.date < $1.date }
    }

    /// What is new between two reads. The first read announces nothing.
    static func news(seen: Set<String>?, page: [TeamEvent], now: Date) -> [TeamEvent] {
        guard let seen else { return [] }
        return page.filter { !seen.contains($0.id) && now.timeIntervalSince($0.date) < fresh }.sorted {
            $0.date < $1.date
        }
    }

    /// The notification's text for one or several news items at once.
    public static func headline(_ news: [TeamEvent]) -> (title: String, body: String)? {
        guard let last = news.last else { return nil }
        if news.count == 1 {
            return (
                "\(last.who) \(last.action)", [last.title, last.shortRepo].compactMap { $0 }.joined(separator: " · ")
            )
        }
        let people = unique(news.map(\.who))
        let repos = unique(news.map(\.shortRepo))
        let names =
            people.count > 2 ? "\(people[0]) e mais \(people.count - 1) pessoas" : people.joined(separator: " e ")
        return ("\(names): \(news.count) novidades", repos.joined(separator: ", "))
    }

    private static func unique(_ items: [String]) -> [String] {
        var seen = Set<String>()
        return items.filter { seen.insert($0).inserted }
    }
}

/// Decides when the bird sings. Kept apart from the sound so it can be tested.
public struct SongRules: Sendable {
    public enum Answer: Sendable, Equatable {
        case sing
        /// Shows the movement, without sound.
        case quiet
    }
    /// Between one song and the next, whoever it is for.
    public static let pause: TimeInterval = 20
    /// For the same person on the same branch: four fixes pushed in five minutes get a single song.
    public static let sameWork: TimeInterval = 300
    private var last: Date?
    private var sung: [String: Date] = [:]

    public init() {}

    public mutating func ask(works: Set<String>, now: Date, soundOn: Bool, inCall: Bool) -> Answer {
        guard soundOn, !inCall else { return .quiet }
        // A clock set back can't silence the bird forever.
        if let last, (0..<Self.pause).contains(now.timeIntervalSince(last)) { return .quiet }
        sung = sung.filter { (0..<Self.sameWork).contains(now.timeIntervalSince($0.value)) }
        guard works.contains(where: { sung[$0] == nil }) else { return .quiet }
        for work in works { sung[work] = now }
        last = now
        return .sing
    }
}
