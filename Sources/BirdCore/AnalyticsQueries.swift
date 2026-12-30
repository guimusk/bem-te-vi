import Foundation

/// A stretch of a project's main branch, or the rest of one that didn't fit in a page.
public struct EffortAsk: Sendable, Hashable {
    public let repo: String, days: DateInterval
    public var cursor: String?
    public init(repo: String, days: DateInterval, cursor: String? = nil) {
        self.repo = repo
        self.days = days
        self.cursor = cursor
    }
}

public struct EffortPage: Sendable {
    public var efforts: [Effort], next: String?
    /// The last commit before this stretch. Everything in between is empty and needs no reading.
    public var older: Date?
    public init(efforts: [Effort], next: String? = nil, older: Date? = nil) {
        self.efforts = efforts
        self.next = next
        self.older = older
    }
}

public struct PullAsk: Sendable, Hashable {
    public let repo: String
    public var cursor: String?
    public init(repo: String, cursor: String? = nil) {
        self.repo = repo
        self.cursor = cursor
    }
}

/// Pull requests, the ones that changed last first.
public struct PullPage: Sendable {
    public var pulls: [PullFact], next: String?
    /// When the last one of the page changed.
    public var oldest: Date?
    public init(pulls: [PullFact], next: String? = nil, oldest: Date? = nil) {
        self.pulls = pulls
        self.next = next
        self.oldest = oldest
    }
}

public struct RunFactsPage: Sendable {
    public var facts: [RunFact]
    /// Where to go on from. Nil when there is nothing older in what was asked.
    public var next: Date?
    /// The oldest one still going: it has to be read again.
    public var going: Date?
    public init(facts: [RunFact], next: Date? = nil, going: Date? = nil) {
        self.facts = facts
        self.next = next
        self.going = going
    }
}

/// The person's contributions, as GitHub counts them on the profile.
public struct ProfileYear: Sendable, Equatable {
    /// By "2026-12-30".
    public var counts: [String: Int], before: Int
    public init(counts: [String: Int], before: Int) {
        self.counts = counts
        self.before = before
    }
}

/// Everything here is only read while the analytics are open.
public protocol AnalyticsSource: Sendable {
    func me() async throws -> String
    func tips(_ repos: [String]) async throws -> Reply<[String: String]>
    func profile(from: Date, before: Date, to: Date) async throws -> Reply<ProfileYear>
    /// One that can't be read is left out.
    func efforts(_ asks: [EffortAsk], me: String) async throws -> Reply<[EffortAsk: EffortPage]>
    func pullFacts(_ asks: [PullAsk], me: String) async throws -> Reply<[PullAsk: PullPage]>
    func runFacts(repo: String, from: Date, to: Date, me: String) async throws -> Reply<RunFactsPage>
    func progress(repo: String, id: Int64) async throws -> Reply<RunProgress>
}

extension CommitsQuery {
    /// Projects by variables, one field for each. The names never go inside the question.
    private init(_ repos: [String], variables more: [String: (type: String, value: String)], field: (Int) -> String) {
        var values = more
        var fields: [String] = []
        for (i, repo) in repos.enumerated() {
            let parts = repo.split(separator: "/", maxSplits: 1).map(String.init)
            values["o\(i)"] = ("String", parts.first ?? "")
            values["n\(i)"] = ("String", parts.count > 1 ? parts[1] : "")
            fields.append("p\(i): repository(owner: $o\(i), name: $n\(i)) { \(field(i)) }")
        }
        let types = values.sorted { $0.key < $1.key }.map { "$\($0.key): \($0.value.type)!" }
        self.init(
            query: "query(\(types.joined(separator: ", "))) { \(fields.joined(separator: " ")) }",
            variables: values.mapValues(\.value))
    }

    static func efforts(_ asks: [EffortAsk]) -> CommitsQuery {
        var more: [String: (type: String, value: String)] = [:]
        for (i, ask) in asks.enumerated() {
            let (since, until) = edges(of: ask.days)
            more["s\(i)"] = ("GitTimestamp", since)
            more["u\(i)"] = ("GitTimestamp", until)
            if let cursor = ask.cursor {
                more["c\(i)"] = ("String", cursor)
            } else {
                more["b\(i)"] = ("GitTimestamp", ask.days.start.addingTimeInterval(-1).formatted(.iso8601))
            }
        }
        return CommitsQuery(asks.map(\.repo), variables: more) { i in
            let after = asks[i].cursor == nil ? "" : ", after: $c\(i)"
            let older =
                asks[i].cursor == nil ? " older: history(until: $b\(i), first: 1) { nodes { committedDate } }" : ""
            return """
                defaultBranchRef { target { ... on Commit { \
                page: history(since: $s\(i), until: $u\(i), first: 100\(after)) { pageInfo { hasNextPage endCursor } \
                nodes { oid messageHeadline authoredDate committedDate parents { totalCount } \
                author { name user { login } } } }\(older) } } }
                """
        }
    }

    static func pulls(_ asks: [PullAsk]) -> CommitsQuery {
        var more: [String: (type: String, value: String)] = [:]
        for (i, ask) in asks.enumerated() { if let cursor = ask.cursor { more["c\(i)"] = ("String", cursor) } }
        return CommitsQuery(asks.map(\.repo), variables: more) { i in
            let after = asks[i].cursor == nil ? "" : ", after: $c\(i)"
            return """
                pullRequests(first: 100, orderBy: { field: UPDATED_AT, direction: DESC }\(after)) { \
                pageInfo { hasNextPage endCursor } nodes { id createdAt mergedAt updatedAt author { login } } }
                """
        }
    }

    static func profile(from: Date, before: Date, to: Date) -> CommitsQuery {
        CommitsQuery(
            query: """
                query($a: DateTime!, $b: DateTime!, $c: DateTime!, $d: DateTime!) { viewer { \
                year: contributionsCollection(from: $c, to: $d) { contributionCalendar { totalContributions \
                weeks { contributionDays { date contributionCount } } } } \
                before: contributionsCollection(from: $a, to: $b) { contributionCalendar { totalContributions } } } }
                """,
            variables: [
                "a": before.formatted(.iso8601), "b": from.addingTimeInterval(-1).formatted(.iso8601),
                "c": from.formatted(.iso8601), "d": to.formatted(.iso8601),
            ])
    }
}

// MARK: - Answers

struct EffortsAnswer: Decodable, Sendable {
    struct Node: Decodable, Sendable {
        let oid: String?, messageHeadline: String?, authoredDate: Date?, committedDate: Date?
        let parents: GraphAnswer.Parents?, author: GraphAnswer.Author?

        /// The same rules as today's chart: no merges, no bots, and the time it was written if on the same day.
        func effort(of repo: String, me: String, calendar: Calendar) -> Effort? {
            guard let oid, let committedDate, author?.isBot != true, (parents?.totalCount ?? 0) < 2 else { return nil }
            let written = authoredDate.flatMap { calendar.isDate($0, inSameDayAs: committedDate) ? $0 : nil }
            return Effort(
                id: oid, repo: repo, date: written ?? committedDate,
                isMine: author?.user?.login.lowercased() == me.lowercased(),
                kind: Effort.Kind(title: messageHeadline ?? ""), calendar: calendar)
        }
    }
    struct Page: Decodable, Sendable { let pageInfo: GraphAnswer.PageInfo?, nodes: [Node?]? }
    struct Target: Decodable, Sendable { let page: Page?, older: Page? }
    struct Branch: Decodable, Sendable { let target: Target? }
    struct Repo: Decodable, Sendable { let defaultBranchRef: Branch? }

    let data: [String: Repo?]?, errors: [GraphAnswer.Problem]?

    func pages(
        _ asks: [EffortAsk], me: String, rate: RateInfo?, now: Date = .now, calendar: Calendar = .current
    ) throws -> [EffortAsk: EffortPage] {
        try GraphAnswer.Problem.check(errors, rate: rate, now: now)
        guard let data else { throw FetchError.badResponse }
        var pages: [EffortAsk: EffortPage] = [:]
        for (i, ask) in asks.enumerated() {
            guard let repo = data["p\(i)"].flatMap({ $0 }) else { continue }
            // Without a main branch the project is empty: it was read, and has nothing.
            let target = repo.defaultBranchRef?.target
            // A page that failed on GitHub's side isn't an empty one.
            if repo.defaultBranchRef != nil, target?.page == nil { continue }
            let info = target?.page?.pageInfo
            // Without an answer about what came before, nothing can be skipped.
            let isUnknown = target != nil && target?.older == nil
            let older = isUnknown ? Date.distantFuture : target?.older?.nodes?.first??.committedDate
            pages[ask] = EffortPage(
                efforts: (target?.page?.nodes ?? []).compactMap {
                    $0?.effort(of: ask.repo, me: me, calendar: calendar)
                },
                next: info?.hasNextPage == true ? info?.endCursor : nil,
                older: older)
        }
        return pages
    }
}

struct PullsAnswer: Decodable, Sendable {
    struct Node: Decodable, Sendable {
        let id: String, createdAt: Date, mergedAt: Date?, updatedAt: Date, author: GraphAnswer.User?
    }
    struct Page: Decodable, Sendable { let pageInfo: GraphAnswer.PageInfo?, nodes: [Node?]? }
    struct Repo: Decodable, Sendable { let pullRequests: Page? }

    let data: [String: Repo?]?, errors: [GraphAnswer.Problem]?

    func pages(_ asks: [PullAsk], me: String, rate: RateInfo?, now: Date = .now) throws -> [PullAsk: PullPage] {
        try GraphAnswer.Problem.check(errors, rate: rate, now: now)
        guard let data else { throw FetchError.badResponse }
        var pages: [PullAsk: PullPage] = [:]
        for (i, ask) in asks.enumerated() {
            guard let page = data["p\(i)"].flatMap({ $0 })?.pullRequests else { continue }
            let nodes = (page.nodes ?? []).compactMap { $0 }
            pages[ask] = PullPage(
                pulls: nodes.filter { $0.author.map { Team.isBot($0.login, type: nil) } != true }.map {
                    PullFact(
                        id: $0.id, repo: ask.repo, opened: $0.createdAt, merged: $0.mergedAt,
                        isMine: $0.author?.login.lowercased() == me.lowercased())
                },
                next: page.pageInfo?.hasNextPage == true ? page.pageInfo?.endCursor : nil,
                oldest: nodes.last?.updatedAt)
        }
        return pages
    }
}

struct ProfileAnswer: Decodable, Sendable {
    struct Day: Decodable, Sendable { let date: String, contributionCount: Int }
    struct Week: Decodable, Sendable { let contributionDays: [Day] }
    struct Calendar: Decodable, Sendable { let totalContributions: Int, weeks: [Week]? }
    struct Collection: Decodable, Sendable { let contributionCalendar: Calendar }
    struct Viewer: Decodable, Sendable { let year: Collection, before: Collection }
    struct Whole: Decodable, Sendable { let viewer: Viewer? }

    let data: Whole?, errors: [GraphAnswer.Problem]?

    func year(rate: RateInfo?, now: Date = .now) throws -> ProfileYear {
        try GraphAnswer.Problem.check(errors, rate: rate, now: now)
        guard let viewer = data?.viewer else { throw FetchError.badResponse }
        let days = (viewer.year.contributionCalendar.weeks ?? []).flatMap(\.contributionDays)
        return ProfileYear(
            counts: Dictionary(days.map { ($0.date, $0.contributionCount) }, uniquingKeysWith: { $1 }),
            before: viewer.before.contributionCalendar.totalContributions)
    }
}

/// Only what the numbers need from a run.
struct RunRows: Decodable, Sendable {
    struct Row: Decodable, Sendable {
        let id: Int64, status: String?, conclusion: String?, created: Date, started: Date?, updated: Date
        let actor: GraphAnswer.User?
        enum CodingKeys: String, CodingKey {
            case id, status, conclusion, actor
            case created = "created_at"
            case started = "run_started_at"
            case updated = "updated_at"
        }
    }
    static let size = 100
    let rows: [Row]
    enum CodingKeys: String, CodingKey { case rows = "workflow_runs" }

    /// GitHub stops at a thousand runs in one search: instead of turning pages, each one starts where the last ended.
    func page(repo: String, to: Date, me: String) -> RunFactsPage {
        let oldest = rows.map(\.created).min()
        return RunFactsPage(
            facts: rows.filter { $0.status == "completed" }.map { row in
                let started = row.started ?? row.created
                return RunFact(
                    id: row.id, repo: repo, started: started, seconds: max(0, row.updated.timeIntervalSince(started)),
                    outcome: Run.Outcome(row.conclusion), isMine: row.actor?.login.lowercased() == me.lowercased())
            },
            next: rows.count < Self.size ? nil : oldest.flatMap { $0 < to ? $0 : nil },
            going: rows.filter { $0.status != "completed" }.map(\.created).min())
    }
}

extension GitHubClient: AnalyticsSource {
    public func profile(from: Date, before: Date, to: Date) async throws -> Reply<ProfileYear> {
        let reply: Reply<ProfileAnswer> = try await ask(.profile(from: from, before: before, to: to))
        return Reply(value: try reply.value?.year(rate: reply.rate), rate: reply.rate)
    }

    public func efforts(_ asks: [EffortAsk], me: String) async throws -> Reply<[EffortAsk: EffortPage]> {
        let reply: Reply<EffortsAnswer> = try await ask(.efforts(asks))
        return Reply(value: try reply.value?.pages(asks, me: me, rate: reply.rate), rate: reply.rate)
    }

    public func pullFacts(_ asks: [PullAsk], me: String) async throws -> Reply<[PullAsk: PullPage]> {
        let reply: Reply<PullsAnswer> = try await ask(.pulls(asks))
        return Reply(value: try reply.value?.pages(asks, me: me, rate: reply.rate), rate: reply.rate)
    }

    public func runFacts(repo: String, from: Date, to: Date, me: String) async throws -> Reply<RunFactsPage> {
        let days = "\(from.formatted(.iso8601))..\(to.formatted(.iso8601))"
        let reply: Reply<RunRows> = try await get(
            "/repos/\(repo)/actions/runs?per_page=\(RunRows.size)&exclude_pull_requests=true&created=\(days)")
        return Reply(value: reply.value?.page(repo: repo, to: to, me: me), rate: reply.rate)
    }
}
