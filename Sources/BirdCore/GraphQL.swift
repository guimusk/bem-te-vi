import Foundation

/// The questions about commits, in GitHub's query language: many projects fit in a single request.
/// They only read. GitHub takes them as POST because the question goes in the body.
struct CommitsQuery: Encodable, Sendable {
    let query: String, variables: [String: String]

    private static let page = """
        fragment Page on CommitHistoryConnection { pageInfo { hasNextPage endCursor } nodes { \
        oid authoredDate committedDate parents { totalCount } author { name user { login } } } }
        """

    /// The names go as variables, never inside the question.
    private init(_ repos: [String], more: [String: String] = [:], fragment: String = "", target: String) {
        var variables = more
        var fields: [String] = []
        for (i, repo) in repos.enumerated() {
            let parts = repo.split(separator: "/", maxSplits: 1).map(String.init)
            variables["o\(i)"] = parts.first ?? ""
            variables["n\(i)"] = parts.count > 1 ? parts[1] : ""
            fields.append(
                "r\(i): repository(owner: $o\(i), name: $n\(i)) { defaultBranchRef { target { \(target) } } }")
        }
        let types = variables.keys.sorted().map { key in
            "$\(key): \(key.hasPrefix("since") || key.hasPrefix("until") ? "GitTimestamp" : "String")!"
        }
        query = "query(\(types.joined(separator: ", "))) { \(fields.joined(separator: " ")) } \(fragment)"
        self.variables = variables
    }

    static func tips(_ repos: [String]) -> CommitsQuery { CommitsQuery(repos, target: "oid") }

    static func histories(_ repos: [String], days: [DateInterval]) -> CommitsQuery {
        var more: [String: String] = [:]
        var fields = ["oid"]
        for (i, day) in days.enumerated() {
            (more["since\(i)"], more["until\(i)"]) = edges(of: day)
            fields.append("d\(i): history(since: $since\(i), until: $until\(i), first: 100) { ...Page }")
        }
        fields.append("people: history(first: 100) { nodes { author { name user { login } } } }")
        return CommitsQuery(
            repos, more: more, fragment: page, target: "oid ... on Commit { \(fields.joined(separator: " ")) }")
    }

    static func next(_ repo: String, day: DateInterval, after cursor: String) -> CommitsQuery {
        let (since, until) = edges(of: day)
        return CommitsQuery(
            [repo], more: ["since0": since, "until0": until, "cursor": cursor], fragment: page,
            target:
                "oid ... on Commit { d0: history(since: $since0, until: $until0, first: 100, after: $cursor) { ...Page } }"
        )
    }

    /// GitHub includes the last instant, and a day ends where the next one begins.
    private static func edges(of day: DateInterval) -> (String, String) {
        (day.start.formatted(.iso8601), day.end.addingTimeInterval(-1).formatted(.iso8601))
    }
}

struct GraphAnswer: Decodable, Sendable {
    struct Problem: Decodable, Sendable { let type: String? }
    struct Repo: Decodable, Sendable { let defaultBranchRef: Branch? }
    struct Branch: Decodable, Sendable { let target: Target? }
    struct User: Decodable, Sendable { let login: String }
    struct Author: Decodable, Sendable {
        let name: String?, user: User?
        var isBot: Bool { name?.hasSuffix("[bot]") == true || user.map { Team.isBot($0.login, type: nil) } == true }
    }
    struct Parents: Decodable, Sendable { let totalCount: Int }
    struct Node: Decodable, Sendable {
        let oid: String?, authoredDate: Date?, committedDate: Date?, parents: Parents?, author: Author?

        /// Counts at the time it was written. If that was on another day, at the time it got to the branch.
        func commit(of repo: String, on day: DateInterval) -> Commit? {
            guard let oid, let committedDate, (parents?.totalCount ?? 0) < 2, author?.isBot != true else { return nil }
            let written = authoredDate.flatMap { day.start <= $0 && $0 < day.end ? $0 : nil }
            return Commit(id: oid, repo: repo, who: author?.user?.login, date: written ?? committedDate)
        }
    }
    struct PageInfo: Decodable, Sendable { let hasNextPage: Bool, endCursor: String? }
    struct Page: Decodable, Sendable { let pageInfo: PageInfo?, nodes: [Node?]? }
    struct Target: Decodable, Sendable {
        let oid: String, people: Page?, days: [Int: Page]

        private struct Key: CodingKey {
            let stringValue: String
            var intValue: Int? { nil }
            init(stringValue: String) { self.stringValue = stringValue }
            init?(intValue: Int) { nil }
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            oid = try c.decode(String.self, forKey: Key(stringValue: "oid"))
            people = try c.decodeIfPresent(Page.self, forKey: Key(stringValue: "people"))
            var days: [Int: Page] = [:]
            for key in c.allKeys where key.stringValue.hasPrefix("d") {
                if let i = Int(key.stringValue.dropFirst()) { days[i] = try c.decode(Page.self, forKey: key) }
            }
            self.days = days
        }
    }

    let data: [String: Repo?]?, errors: [Problem]?

    /// The projects that answered, in the order they were asked.
    func repos(_ asked: [String], rate: RateInfo?, now: Date = .now) throws -> [(name: String, target: Target?)] {
        if errors?.contains(where: { $0.type == "RATE_LIMITED" }) == true {
            throw FetchError.rateLimited(until: rate?.reset ?? now.addingTimeInterval(60))
        }
        guard let data else { throw FetchError.badResponse }
        return asked.enumerated().compactMap { i, name in
            // Without a main branch, the project is empty: it was read, and has nothing.
            data["r\(i)"].flatMap { $0 }.map { (name, $0.defaultBranchRef?.target) }
        }
    }
}

extension GitHubClient: CommitsSource {
    /// A day in one project goes up to a thousand commits.
    private static let pages = 10

    public func tips(_ repos: [String]) async throws -> Reply<[String: String]> {
        let reply = try await ask(.tips(repos))
        let found = try reply.value?.repos(repos, rate: reply.rate) ?? []
        return Reply(
            value: Dictionary(found.map { ($0.name, $0.target?.oid ?? "") }, uniquingKeysWith: { a, _ in a }),
            rate: reply.rate)
    }

    public func histories(_ repos: [String], days: [DateInterval]) async throws -> Reply<[String: CommitHistory]> {
        let reply = try await ask(.histories(repos, days: days))
        var rate = reply.rate
        var all: [String: CommitHistory] = [:]
        for (name, target) in try reply.value?.repos(repos, rate: rate) ?? [] {
            var history = CommitHistory(tip: target?.oid ?? "", commits: [])
            for (i, day) in days.enumerated() {
                var page = target?.days[i]
                var read = 1
                while let current = page {
                    history.commits += (current.nodes ?? []).compactMap { $0?.commit(of: name, on: day) }
                    page = nil
                    if current.pageInfo?.hasNextPage == true, let cursor = current.pageInfo?.endCursor,
                        read < Self.pages
                    {
                        let more = try await ask(.next(name, day: day, after: cursor))
                        rate = more.rate ?? rate
                        page = try more.value?.repos([name], rate: rate).first?.target?.days[0]
                        read += 1
                    }
                }
            }
            let authors = (target?.people?.nodes ?? []).compactMap { $0?.author }
            history.people = Set(authors.filter { !$0.isBot }.compactMap { $0.user?.login })
                .union(history.commits.compactMap(\.who))
            all[name] = history
        }
        return Reply(value: all, rate: rate)
    }

    public func pushed(since date: Date) async throws -> [String] {
        (try await projects(page: 1).value ?? []).filter { ($0.pushedAt ?? .distantPast) >= date }.map(\.name)
    }
}
