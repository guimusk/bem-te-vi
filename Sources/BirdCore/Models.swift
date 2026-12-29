import Foundation

/// A run of GitHub Actions or of Woodpecker.
public struct Run: Decodable, Sendable, Equatable, Identifiable {
    /// Where it runs, and where its page opens.
    public enum Host: Sendable { case github, woodpecker }

    public let runID: Int64
    public let workflow: String
    public let branch: String
    public let status: String
    public let conclusion: String?
    public let attempt: Int
    public let startedAt: Date
    public let updatedAt: Date
    public let url: URL
    /// The commit or pull request it runs for, who caused it and how.
    public let title: String?, who: String?, event: String?
    public var repo: String = ""
    public var host = Host.github

    /// Re-running keeps the id and raises the attempt: each attempt counts as a run.
    public var id: String { "\(runID)-\(attempt)" }

    enum CodingKeys: String, CodingKey {
        case runID = "id"
        case workflow = "name"
        case branch = "head_branch"
        case status, conclusion
        case attempt = "run_attempt"
        case createdAt = "created_at"
        case startedAt = "run_started_at"
        case updatedAt = "updated_at"
        case url = "html_url"
        case title = "display_title"
        case actor, event
    }
    private struct Actor: Decodable { let login: String }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        runID = try c.decode(Int64.self, forKey: .runID)
        workflow = try c.decodeIfPresent(String.self, forKey: .workflow) ?? "sem nome"
        branch = try c.decodeIfPresent(String.self, forKey: .branch) ?? "sem branch"
        status = try c.decodeIfPresent(String.self, forKey: .status) ?? "queued"
        conclusion = try c.decodeIfPresent(String.self, forKey: .conclusion)
        attempt = try c.decodeIfPresent(Int.self, forKey: .attempt) ?? 1
        startedAt =
            try c.decodeIfPresent(Date.self, forKey: .startedAt)
            ?? c.decode(Date.self, forKey: .createdAt)
        updatedAt = try c.decode(Date.self, forKey: .updatedAt)
        url = try c.decode(URL.self, forKey: .url)
        title = try c.decodeIfPresent(String.self, forKey: .title)
        who = try c.decodeIfPresent(Actor.self, forKey: .actor)?.login
        event = try c.decodeIfPresent(String.self, forKey: .event)
    }

    public init(
        runID: Int64, repo: String, workflow: String, branch: String, status: String,
        conclusion: String? = nil, attempt: Int = 1, startedAt: Date, updatedAt: Date, url: URL,
        title: String? = nil, who: String? = nil, event: String? = nil
    ) {
        self.runID = runID
        self.repo = repo
        self.workflow = workflow
        self.branch = branch
        self.status = status
        self.conclusion = conclusion
        self.attempt = attempt
        self.startedAt = startedAt
        self.updatedAt = updatedAt
        self.url = url
        self.title = title
        self.who = who
        self.event = event
    }

    public var isFinished: Bool { status == "completed" }
    /// Waiting for someone's approval on GitHub. That can take days, so it doesn't count as running.
    public var isWaitingApproval: Bool { status == "waiting" }
    public var isBusy: Bool { !isFinished && !isWaitingApproval }
    public var isRunning: Bool { status == "in_progress" }
    /// Started by the clock, not by someone.
    public var isScheduled: Bool { event == "schedule" }
    public var duration: TimeInterval { max(0, updatedAt.timeIntervalSince(startedAt)) }

    public var outcome: Outcome { Outcome(conclusion) }
    public enum Outcome: Sendable {
        case success, failure, cancelled, other
        init(_ conclusion: String?) {
            self =
                switch conclusion {
                case "success": .success
                case "failure", "timed_out", "startup_failure": .failure
                case "cancelled": .cancelled
                default: .other
                }
        }
    }

    /// What made it run, in the person's words. Nil when it says nothing more than the title does.
    public var cause: String? {
        switch event {
        case "schedule": "agendada"
        case "workflow_dispatch": "iniciada à mão"
        case "pull_request", "pull_request_target": "por um PR"
        case "push": "por um commit"
        case "merge_group": "pela fila de merge"
        case "release": "por um lançamento"
        default: nil
        }
    }

    public var statusText: String {
        if !isFinished { return isRunning ? "Rodando" : isWaitingApproval ? "Esperando aprovação" : "Na fila" }
        switch conclusion {
        case "success": return "Passou"
        case "timed_out": return "Falhou por tempo"
        case "failure", "startup_failure": return "Falhou"
        case "cancelled": return "Cancelada"
        case "skipped": return "Pulada"
        case "action_required": return "Precisa de ação"
        default: return "Terminou"
        }
    }
}

struct RunsPage: Decodable {
    let runs: [Run]
    enum CodingKeys: String, CodingKey { case runs = "workflow_runs" }
}
struct JobsPage: Decodable {
    struct Job: Decodable {
        let name: String?, status: String?, conclusion: String?, labels: [String]?, steps: [Step]?
        let startedAt: Date?, completedAt: Date?
        enum CodingKeys: String, CodingKey {
            case name, status, conclusion, labels, steps
            case startedAt = "started_at"
            case completedAt = "completed_at"
        }
    }
    struct Step: Decodable { let name: String, status: String, conclusion: String? }
    let jobs: [Job]
}

/// One of the machines' tasks inside a run.
public struct Job: Sendable, Equatable {
    public let name: String, status: String, outcome: Run.Outcome, isSkipped: Bool
    public let startedAt: Date?, completedAt: Date?
    /// The step it is at or, if it failed, the one where it stopped.
    public let step: String?

    public var isFinished: Bool { status == "completed" }
    public var isRunning: Bool { status == "in_progress" }
    /// How long it took, or has been taking.
    public func duration(now: Date) -> TimeInterval? {
        guard let startedAt, !isSkipped, isFinished || isRunning else { return nil }
        return max(0, (completedAt ?? now).timeIntervalSince(startedAt))
    }

    public init(
        name: String, status: String, conclusion: String? = nil, startedAt: Date? = nil, completedAt: Date? = nil,
        step: String? = nil
    ) {
        self.name = name
        self.status = status
        outcome = Run.Outcome(conclusion)
        isSkipped = conclusion == "skipped"
        self.startedAt = startedAt
        self.completedAt = completedAt
        self.step = step
    }

    /// The failed ones first, then the ones still going, then the rest in GitHub's order.
    public static func ordered(_ jobs: [Job]) -> [Job] {
        let failed = jobs.filter { $0.isFinished && $0.outcome == .failure }
        let going = jobs.filter { !$0.isFinished }
        return failed + going + jobs.filter { $0.isFinished && $0.outcome != .failure }
    }

    init(_ row: JobsPage.Job) {
        let steps = row.steps ?? []
        let step = steps.first { $0.status == "in_progress" } ?? steps.first { Run.Outcome($0.conclusion) == .failure }
        self.init(
            name: row.name ?? "sem nome", status: row.status ?? "queued", conclusion: row.conclusion,
            startedAt: row.startedAt, completedAt: row.completedAt, step: step.map { Words.step($0.name) })
    }
}

/// What a run is doing: on which machine, at which step and how many are done.
public struct RunProgress: Sendable, Equatable {
    public var machines: [String], step: String?, done: Int, total: Int
    public var jobs: [Job]
    /// The furthest this run has been. A job that starts later adds steps, and the bar shouldn't go back.
    var reached = 0.0

    public init(machines: [String], step: String? = nil, done: Int = 0, total: Int = 0, jobs: [Job] = []) {
        self.machines = machines
        self.step = step
        self.done = done
        self.total = total
        self.jobs = jobs
    }

    init(_ page: JobsPage) {
        let steps = page.jobs.flatMap { $0.steps ?? [] }
        machines = Set(page.jobs.flatMap { $0.labels ?? [] }).sorted()
        step = steps.first { $0.status == "in_progress" }.map { Words.step($0.name) }
        done = steps.count { $0.status == "completed" }
        total = steps.count
        jobs = page.jobs.map(Job.init)
    }

    /// What the drawings use: never full while it runs.
    public var drawn: Double { min(0.88, fraction) }
    public var fraction: Double { max(reached, total == 0 ? 0 : Double(done) / Double(total)) }
}

/// What is left of GitHub's request limit, which is shared with everything else that uses `gh`.
public struct RateInfo: Sendable, Equatable {
    public let limit: Int, remaining: Int, reset: Date
    public init(limit: Int, remaining: Int, reset: Date) {
        self.limit = limit
        self.remaining = remaining
        self.reset = reset
    }
}

public enum FetchError: Error, Sendable, Equatable {
    case offline
    case unreachable
    case ghMissing
    case ghLoggedOut
    case unauthorized
    case rateLimited(until: Date)
    case notFound
    case forbidden
    case server(Int)
    case badResponse
}

/// GitHub's answer. A nil `value` means "nothing changed since last time" (304).
public struct Reply<Value: Sendable>: Sendable {
    public let value: Value?, etag: String?, rate: RateInfo?
    public init(value: Value?, etag: String? = nil, rate: RateInfo? = nil) {
        self.value = value
        self.etag = etag
        self.rate = rate
    }
}

public protocol RunsSource: Sendable {
    func runs(repo: String, etag: String?) async throws -> Reply<[Run]>
    func run(repo: String, id: Int64) async throws -> Reply<Run>
    func progress(repo: String, id: Int64) async throws -> Reply<RunProgress>
    /// Each branch's last commit, the latest push first.
    func heads(repo: String, etag: String?) async throws -> Reply<[Head]>
    func statuses(repo: String, commit: String, etag: String?) async throws -> Reply<[CommitStatus]>
    func title(repo: String, commit: String, by who: String?) async throws -> String?
}

/// For a source that only has GitHub Actions.
extension RunsSource {
    public func heads(repo: String, etag: String?) async throws -> Reply<[Head]> { Reply(value: []) }
    public func statuses(repo: String, commit: String, etag: String?) async throws -> Reply<[CommitStatus]> {
        Reply(value: [])
    }
    public func title(repo: String, commit: String, by who: String?) async throws -> String? { nil }
}
