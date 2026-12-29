import Foundation

/// Runs of Woodpecker, a CI people host themselves. It writes on GitHub, as the status of each commit, when a run
/// starts and how it ends: reading it there needs no other login and no other server.
enum Woodpecker {
    /// Statuses of the same commit come from other tools too.
    static let prefix = "ci/woodpecker/"

    /// One run for each workflow of each pipeline.
    static func runs(_ rows: [CommitStatus], of head: Head, repo: String, title: String?) -> [Run] {
        Dictionary(grouping: rows.filter { $0.context.hasPrefix(prefix) }, by: \.link).compactMap { link, rows in
            link.flatMap { run($0, rows, of: head, repo: repo, title: title) }
        }
        .sorted { ($0.startedAt, $0.runID) > ($1.startedAt, $1.runID) }
    }

    private static func run(
        _ link: String, _ rows: [CommitStatus], of head: Head, repo: String, title: String?
    ) -> Run? {
        let rows = rows.sorted { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
        guard let url = URL(string: link), Links.isPipeline(url), let first = rows.first, let last = rows.last else {
            return nil
        }
        // They can arrive out of order: "pending" a second after "running". So the furthest one counts, not the last.
        let end = rows.last { $0.state != "pending" }
        let running = rows.first { $0.says("running") }
        let isWaiting = end == nil && running == nil && last.says("approval")

        let parts = first.context.dropFirst(prefix.count).split(separator: "/", maxSplits: 1).map(String.init)
        let event = parts.count > 1 ? event(parts[0]) : nil
        // The branch's last push says nothing about who asked for these.
        let isPushed = event == "push" || event == "pull_request"
        var run = Run(
            runID: number(link), repo: repo, workflow: parts.last ?? "sem nome", branch: head.branch,
            status: end != nil ? "completed" : isWaiting ? "waiting" : running != nil ? "in_progress" : "queued",
            conclusion: end.map(conclusion), startedAt: (running ?? first).createdAt,
            updatedAt: (end ?? last).createdAt, url: url, title: title, who: isPushed ? head.who : nil, event: event)
        run.host = .woodpecker
        return run
    }

    /// A server that was turned off never tells the end.
    static func isLost(_ run: Run, now: Date) -> Bool { run.isBusy && now.timeIntervalSince(run.updatedAt) > 86400 }

    private static func conclusion(_ row: CommitStatus) -> String {
        if row.state == "success" { return "success" }
        if row.says("skipped") { return "skipped" }
        return row.says("cancel") || row.says("rejected") ? "cancelled" : "failure"
    }

    /// GitHub's name for the same event.
    private static func event(_ name: String) -> String? {
        switch name {
        case "pr": "pull_request"
        case "cron": "schedule"
        case "manual": "workflow_dispatch"
        case "push", "release": name
        default: nil
        }
    }

    /// The same number each time for the same address (FNV-1a), as GitHub's runs have. Swift's own hash changes.
    private static func number(_ text: String) -> Int64 {
        Int64(text.utf8.reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 } & UInt64(Int64.max))
    }
}

/// A row of `/repos/{owner}/{repo}/commits/{sha}/statuses`.
public struct CommitStatus: Decodable, Sendable, Equatable {
    let id: Int64, context: String, state: String, description: String?, link: String?, createdAt: Date
    enum CodingKeys: String, CodingKey {
        case id, context, state, description
        case link = "target_url"
        case createdAt = "created_at"
    }
    func says(_ word: String) -> Bool { description?.lowercased().contains(word) == true }

    public init(id: Int64, context: String, state: String, description: String?, link: String?, createdAt: Date) {
        self.id = id
        self.context = context
        self.state = state
        self.description = description
        self.link = link
        self.createdAt = createdAt
    }
}

/// The last commit pushed to a branch: where a run may be.
public struct Head: Sendable, Equatable {
    public let branch: String, commit: String, who: String?, date: Date
    public init(branch: String, commit: String, who: String?, date: Date) {
        self.branch = branch
        self.commit = commit
        self.who = who
        self.date = date
    }

    /// Of a page of activity, newest first. A deleted branch has none.
    static func list(_ rows: [ActivityRow]) -> [Head] {
        var branches: Set<String> = []
        var commits: Set<String> = []
        return rows.compactMap { row in
            let prefix = "refs/heads/"
            guard row.ref.hasPrefix(prefix), branches.insert(row.ref).inserted, row.type != "branch_deletion",
                commits.insert(row.after).inserted
            else { return nil }
            return Head(
                branch: String(row.ref.dropFirst(prefix.count)), commit: row.after, who: row.actor?.login,
                date: row.timestamp)
        }
    }
}

/// What is known about the runs of a repository outside GitHub Actions, and what is worth reading again.
struct Pipelines {
    struct Commit {
        var head: Head, etag: String?, runs: [Run] = [], title: String?, lastRead: Date
        var isBusy: Bool { runs.contains(where: \.isBusy) }
    }
    /// The branches pushed last, and the main one, where the scheduled runs are.
    static let branches = 4
    /// Right after a push, a run may be about to start.
    static let fresh: TimeInterval = 600
    static let interval: TimeInterval = 60

    var etag: String?
    var heads: [Head] = []
    var commits: [String: Commit] = [:]
    /// Nil until the first read, which announces nothing.
    var lastRead: Date?

    var runs: [Run] { commits.values.flatMap(\.runs) }
    var isUsed: Bool { commits.values.contains { !$0.runs.isEmpty } }

    /// The commits to read now. An answer that didn't change doesn't count against the limit, but it is still a request.
    func due(now: Date) -> [Head] {
        var wanted = heads.enumerated().filter { $0 < Self.branches || ["main", "master"].contains($1.branch) }
            .map(\.element)
        let known = Set(wanted.map(\.commit))
        // Another push came, but the older one is still running.
        wanted += commits.values.filter { $0.isBusy && !known.contains($0.head.commit) }.map(\.head)
        return wanted.filter { head in
            guard let commit = commits[head.commit] else { return true }
            if commit.isBusy || now.timeIntervalSince(head.date) < Self.fresh { return true }
            return isUsed && now.timeIntervalSince(commit.lastRead) >= Self.interval
        }
    }

    /// Only the latest ones: the panel shows a few, and the app is open all day.
    mutating func trim() {
        let current = Set(heads.map(\.commit))
        let old = commits.values.filter { !current.contains($0.head.commit) && !$0.isBusy }
            .sorted { $0.head.date > $1.head.date }
        for commit in old.dropFirst(10) { commits[commit.head.commit] = nil }
    }
}

/// The only addresses the app opens.
public enum Links {
    public static func opens(_ url: URL) -> Bool {
        url.scheme == "https" && url.host() == "github.com" || isPipeline(url)
    }

    /// Whoever can write on a commit chooses this address, so it has to look like one of Woodpecker's.
    static func isPipeline(_ url: URL) -> Bool {
        url.scheme == "https" && url.host()?.isEmpty == false && url.user() == nil && url.query() == nil
            && url.path().wholeMatch(of: /(?:\/[\w.-]+)*\/repos\/\d+\/pipeline\/\d+(?:\/\d+)?/) != nil
    }
}
