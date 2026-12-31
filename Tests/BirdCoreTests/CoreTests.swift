import Foundation
import Testing

@testable import BirdCore

let t0 = Date(timeIntervalSince1970: 1_800_000_000)
let repo = "dono/exemplo"

func make(
    _ id: Int64, _ status: String, _ conclusion: String? = nil, attempt: Int = 1, updated: Date = t0,
    repo: String = repo
) -> Run {
    Run(
        runID: id, repo: repo, workflow: "testes", branch: "main", status: status, conclusion: conclusion,
        attempt: attempt, startedAt: t0.addingTimeInterval(-60), updatedAt: updated,
        url: URL(string: "https://github.com/dono/exemplo/actions/runs/\(id)")!)
}

final class FakeSource: RunsSource, @unchecked Sendable {
    var pages: [String: Result<[Run]?, FetchError>] = [:]
    var single: Run?
    var singleError: FetchError?
    var whileFetchingSingle: (@MainActor () -> Void)?
    var step = RunProgress(machines: ["ubuntu-latest"], step: "Tests", done: 3, total: 10)
    var progressError: FetchError?
    var rate: RateInfo?
    var asked: [String] = []
    var progressCalls = 0
    private let lock = NSLock()
    func runs(repo: String, etag: String?) async throws -> Reply<[Run]> {
        lock.withLock { asked.append(repo) }
        return Reply(value: try pages[repo]!.get(), etag: "x", rate: rate)
    }
    func run(repo: String, id: Int64) async throws -> Reply<Run> {
        await whileFetchingSingle?()
        if let singleError { throw singleError }
        guard let single else { throw FetchError.notFound }
        return Reply(value: single)
    }
    func progress(repo: String, id: Int64) async throws -> Reply<RunProgress> {
        lock.withLock { progressCalls += 1 }
        if let progressError { throw progressError }
        return Reply(value: step)
    }
}

@Suite struct LineupTests {
    /// Adding a repository must not hide the runs of the others while it is read for the first time.
    @Test func whatIsRunningStaysWhileANewRepositoryIsRead() {
        #expect(Rules.icon(loaded: false, busy: 2, lastFailed: false, notice: nil, partial: false) == .busy(2))
        #expect(Rules.icon(loaded: false, busy: 0, lastFailed: true, notice: nil, partial: false) == .loading)
    }

    @Test func theLabelTellsWaitingFromRunning() {
        #expect(Words.load(running: 0, queued: 1) == "1 na fila")
        #expect(Words.load(running: 2, queued: 0) == "2 rodando")
        #expect(Words.load(running: 1, queued: 3) == "1 rodando, 3 na fila")
    }

    @Test func theProgressIsNeverDrawnFullWhileItRuns() {
        #expect(RunProgress(machines: [], done: 8, total: 8).drawn == 0.88)
        #expect(RunProgress(machines: [], done: 1, total: 4).drawn == 0.25)
    }

    @Test func keepsTheOrderAndNeverShowsARunTwice() {
        let active = [make(3, "in_progress"), make(1, "queued"), make(4, "waiting"), make(2, "in_progress")]
        #expect(Rules.lineup(active: active, ended: []).map(\.runID) == [1, 2, 3])
        // The one that ended stays in its place, even if an old reading still says it is running.
        let ended = Rules.lineup(active: active, ended: [make(2, "completed", "success")])
        #expect(ended.map(\.runID) == [1, 2, 3] && ended[1].isFinished)
        // Running it again counts as another run.
        #expect(
            Rules.lineup(active: [make(2, "queued", attempt: 2)], ended: [make(2, "completed", "failure")]).count == 2)
    }
}

@Suite struct ChangeTests {
    @Test func firstReadIsSilent() {
        #expect(Rules.changes(from: nil, lastRead: nil, to: [make(1, "in_progress")], now: t0).isEmpty)
    }
    @Test func startAndFinishOnce() {
        let queued = make(1, "queued")
        let running = make(1, "in_progress")
        let done = make(1, "completed", "success")
        #expect(Rules.changes(from: [], lastRead: t0, to: [queued], now: t0) == [.started(queued)])
        #expect(Rules.changes(from: [queued], lastRead: t0, to: [running], now: t0).isEmpty)
        #expect(Rules.changes(from: [running], lastRead: t0, to: [done], now: t0) == [.finished(done)])
        #expect(Rules.changes(from: [done], lastRead: t0, to: [done], now: t0).isEmpty)
    }
    @Test func rerunCountsAsNew() {
        let again = make(1, "in_progress", attempt: 2)
        #expect(
            Rules.changes(from: [make(1, "completed", "failure")], lastRead: t0, to: [again], now: t0) == [
                .started(again)
            ])
    }
    @Test func fastRunIsReportedButOldOnesAreNot() {
        let fast = make(2, "completed", "success", updated: t0.addingTimeInterval(10))
        #expect(Rules.changes(from: [], lastRead: t0, to: [fast], now: t0.addingTimeInterval(30)) == [.finished(fast)])
        let old = make(3, "completed", "success", updated: t0.addingTimeInterval(-3600))
        #expect(Rules.changes(from: [], lastRead: t0, to: [old], now: t0).isEmpty)
        #expect(
            Rules.changes(from: [make(2, "in_progress")], lastRead: t0, to: [fast], now: t0.addingTimeInterval(7200))
                .isEmpty)
    }
}

@Suite struct ResponseTests {
    func http(_ code: Int, _ headers: [String: String] = [:]) -> HTTPURLResponse {
        HTTPURLResponse(
            url: URL(string: "https://api.github.com")!, statusCode: code, httpVersion: nil, headerFields: headers)!
    }
    func error(_ code: Int, _ headers: [String: String] = [:], _ body: String = "") -> FetchError? {
        do {
            let _: Reply<RunsPage> = try GitHubClient.read(http(code, headers), Data(body.utf8), now: t0)
            return nil
        } catch { return error as? FetchError }
    }
    @Test func decodesRun() throws {
        let json = """
            {"workflow_runs":[{"id":7,"name":null,"head_branch":null,"status":"completed","conclusion":"failure","run_attempt":2,
            "created_at":"2026-12-28T20:29:45Z","run_started_at":"2026-12-28T20:37:09Z","updated_at":"2026-12-28T20:42:40Z",
            "html_url":"https://github.com/dono/exemplo/actions/runs/7"}]}
            """
        let reply: Reply<RunsPage> = try GitHubClient.read(
            http(200, ["X-RateLimit-Limit": "5000", "X-RateLimit-Remaining": "42", "X-RateLimit-Reset": "1800000000"]),
            Data(json.utf8))
        let run = try #require(reply.value?.runs.first)
        #expect(run.id == "7-2" && run.outcome == .failure && run.duration == 331)
        #expect(reply.rate == RateInfo(limit: 5000, remaining: 42, reset: t0))
    }
    @Test func readsStepsAcrossJobs() throws {
        let json = """
            {"jobs":[{"status":"completed","labels":["b"],"steps":[{"name":"Set up job","status":"completed"}]},
            {"status":"in_progress","labels":["a","b"],"steps":[{"name":"Run actions/checkout@11d5","status":"completed"},
            {"name":"Run actions/setup-node@49","status":"in_progress"},{"name":"Tests","status":"pending"}]},{"status":"queued"}]}
            """
        let reply: Reply<JobsPage> = try GitHubClient.read(http(200), Data(json.utf8))
        var progress = RunProgress(try #require(reply.value))
        #expect(progress.jobs.map(\.status) == ["completed", "in_progress", "queued"])
        progress.jobs = []
        #expect(progress == RunProgress(machines: ["a", "b"], step: "setup-node", done: 2, total: 4))
    }
    @Test func mapsErrors() {
        #expect(error(401) == .unauthorized)
        #expect(error(404) == .notFound)
        #expect(error(403) == .forbidden)
        #expect(error(502) == .server(502))
        #expect(error(200, [:], "<html>") == .badResponse)
        #expect(error(429, ["Retry-After": "30"]) == .rateLimited(until: t0.addingTimeInterval(30)))
        #expect(error(403, [:], "secondary rate limit") == .rateLimited(until: t0.addingTimeInterval(60)))
        let end = t0.addingTimeInterval(900)
        #expect(
            error(
                403,
                [
                    "X-RateLimit-Limit": "5000", "X-RateLimit-Remaining": "0",
                    "X-RateLimit-Reset": "\(Int(end.timeIntervalSince1970))",
                ]) == .rateLimited(until: end))
    }
}

@Suite struct RedirectTests {
    /// Where the app goes when GitHub redirects a request to `address`, and whether the login goes along.
    func follow(_ address: String) async -> URLRequest? {
        var original = URLRequest(url: URL(string: "https://api.github.com/repos/dono/antigo")!)
        original.setValue("Bearer segredo", forHTTPHeaderField: "Authorization")
        let task = URLSession.shared.dataTask(with: original)
        defer { task.cancel() }
        let answer = HTTPURLResponse(url: original.url!, statusCode: 301, httpVersion: nil, headerFields: nil)!
        return await GitHubClient().urlSession(
            .shared, task: task, willPerformHTTPRedirection: answer, newRequest: URLRequest(url: URL(string: address)!))
    }
    @Test func theLoginOnlyGoesToGitHub() async {
        let renamed = await follow("https://api.github.com/repositories/7")
        #expect(renamed?.value(forHTTPHeaderField: "Authorization") == "Bearer segredo")
        for address in ["https://example.com/x", "http://api.github.com/x", "https://api.github.com.example.com/x"] {
            #expect(await follow(address) == nil)
        }
    }
}

@MainActor @Suite struct MonitorTests {
    func monitor(_ source: FakeSource, _ repos: [String] = [repo]) -> Monitor { Monitor(repos: repos, source: source) }

    /// How many times whoever draws all of this is told to draw it again.
    @MainActor private final class Redraws {
        var count = 0
        func follow(_ monitor: Monitor) {
            withObservationTracking {
                _ = (monitor.icon, monitor.active, monitor.finished, monitor.notice, monitor.lastRead)
                _ = (monitor.progress, monitor.currentStep, monitor.loaded)
            } onChange: {
                MainActor.assumeIsolated {
                    self.count += 1
                    // The change is only in place after this call.
                    Task { self.follow(monitor) }
                }
            }
        }
    }

    @Test func aRoundWithoutNewsDrawsOnlyTheTimeOfTheRead() async {
        let repos = (0..<30).map { "davi/projeto-\($0)" }
        let source = FakeSource()
        for repo in repos { source.pages[repo] = .success([]) }
        let monitor = monitor(source, repos)
        await monitor.poll(now: t0)
        // Nothing new from here on.
        for repo in repos { source.pages[repo] = .success(nil) }
        let redraws = Redraws()
        redraws.follow(monitor)
        await monitor.poll(now: t0.addingTimeInterval(60))
        #expect(redraws.count == 1)
        #expect(monitor.lastRead == t0.addingTimeInterval(60))
    }
    @Test func newsIsStillToldAtOnce() async {
        let source = FakeSource()
        source.pages[repo] = .success([])
        let monitor = monitor(source)
        await monitor.poll(now: t0)
        let redraws = Redraws()
        redraws.follow(monitor)
        source.pages[repo] = .success([make(1, "in_progress")])
        await monitor.poll(now: t0.addingTimeInterval(60))
        #expect(redraws.count >= 1)
        #expect(monitor.active.count == 1)
        #expect(monitor.icon == .busy(1))
    }

    @Test func followsARunFromStartToFinish() async {
        let source = FakeSource()
        let now = Date.now
        source.pages[repo] = .success([])
        let m = monitor(source)
        var seen: [Change] = []
        m.onChange = { seen.append($0) }
        #expect(m.icon == .loading)
        await m.poll(now: now)
        #expect(m.icon == .idle)
        source.pages[repo] = .success([make(1, "in_progress", updated: now)])
        await m.poll(now: now.addingTimeInterval(30))
        #expect(m.icon == .busy(1))
        #expect(m.progress["1-1"]?.machines == ["ubuntu-latest"] && m.currentStep == "Tests")
        source.pages[repo] = .success([make(1, "completed", "failure", updated: now)])
        await m.poll(now: now.addingTimeInterval(42))
        #expect(m.icon == .failed)
        #expect(seen.count == 2)
        // Steps read while running and at the end, and never again.
        source.pages[repo] = .success(nil)
        await m.poll(now: now.addingTimeInterval(72))
        #expect(source.progressCalls == 2)
        #expect(m.finished.count == 1)
    }

    @Test func onlyBusyReposArePolledFast() async {
        let source = FakeSource()
        let now = Date.now
        source.pages = ["a/a": .success([make(1, "in_progress", repo: "a/a")]), "b/b": .success([])]
        let m = monitor(source, ["a/a", "b/b"])
        await m.poll(now: now)
        source.asked = []
        await m.poll(now: now.addingTimeInterval(12))
        #expect(source.asked == ["a/a"])
        await m.poll(now: now.addingTimeInterval(30))
        #expect(Set(source.asked) == ["a/a", "b/b"])
    }

    @Test func neverClaimsIdleWhenBlind() async {
        let source = FakeSource()
        let now = Date.now
        source.pages[repo] = .success([])
        let m = monitor(source)
        await m.poll(now: now)
        source.pages[repo] = .failure(.offline)
        await m.poll(now: now.addingTimeInterval(30))
        #expect(m.icon == .idle)  // a single failure is no cause for alarm
        await m.poll(now: now.addingTimeInterval(60))
        #expect(m.icon == .unknown)
        #expect(m.notice?.title == "Sem internet")
        source.pages[repo] = .success(nil)
        await m.poll(now: now.addingTimeInterval(90))
        #expect(m.icon == .idle)
        m.setOnline(false)
        #expect(m.icon == .unknown)
    }

    @Test func partialFailureHidesIdleButNotRunning() async {
        let source = FakeSource()
        source.pages = ["a/a": .success([]), "b/b": .failure(.notFound)]
        let m = monitor(source, ["a/a", "b/b"])
        await m.poll()
        #expect(m.icon == .unknown)
        source.pages["a/a"] = .success([make(1, "in_progress", repo: "a/a")])
        await m.poll(now: .now.addingTimeInterval(31))
        #expect(m.icon == .busy(1))
        #expect(m.notice?.blind == false)
    }

    @Test func pausesAtTheEndOfTheLimitAndComesBack() async {
        let source = FakeSource()
        let now = Date.now
        source.pages[repo] = .success([])
        source.rate = RateInfo(limit: 5000, remaining: 40, reset: now.addingTimeInterval(600))
        let m = monitor(source)
        await m.poll(now: now)
        #expect(m.icon == .unknown && m.pausedUntil != nil)
        source.asked = []
        await m.poll(now: now.addingTimeInterval(300))
        #expect(source.asked.isEmpty)
        source.rate = RateInfo(limit: 5000, remaining: 4990, reset: now.addingTimeInterval(4200))
        await m.poll(now: now.addingTimeInterval(603))
        #expect(m.icon == .idle && m.notice == nil)
    }

    @Test func lowLimitSlowsDown() {
        let low = RateInfo(limit: 5000, remaining: 300, reset: t0.addingTimeInterval(600))
        #expect(Rules.interval(busy: true, rate: low, now: t0) == 120)
        #expect(Rules.interval(busy: true, rate: low, now: t0.addingTimeInterval(601)) == 12)
    }

    @Test func runThatLeftThePageIsStillFollowed() async {
        let source = FakeSource()
        let now = Date.now
        source.pages[repo] = .success([make(1, "in_progress", updated: now)])
        let m = monitor(source)
        await m.poll(now: now)
        source.pages[repo] = .success([make(2, "completed", "success", updated: now)])
        source.single = make(1, "completed", "failure", updated: now)
        var seen: [Change] = []
        m.onChange = { seen.append($0) }
        await m.poll(now: now.addingTimeInterval(12))
        #expect(m.busyCount == 0)
        #expect(seen.contains(.finished(source.single!)))
    }

    @Test func stepsAreReadAgainOnlyWhileRunning() async {
        let source = FakeSource()
        let now = Date.now
        source.pages[repo] = .success([make(1, "in_progress"), make(2, "completed", "success")])
        let m = monitor(source)
        await m.poll(now: now)
        #expect(source.progressCalls == 2)
        await m.poll(now: now.addingTimeInterval(12))
        #expect(source.progressCalls == 3)
    }

    @Test func everyRunOnThePanelKeepsItsStepsUpToDate() async {
        let source = FakeSource()
        let now = Date.now
        source.pages[repo] = .success((1...Int64(Monitor.activeLimit)).map { make($0, "in_progress") })
        let m = monitor(source)
        await m.poll(now: now)
        source.step.done = 7
        await m.poll(now: now.addingTimeInterval(12))
        #expect(m.active.count == Monitor.activeLimit && m.active.allSatisfy { m.progress[$0.id]?.done == 7 })
    }

    @Test func theBarNeverGoesBack() async {
        let source = FakeSource()
        let now = Date.now
        source.pages[repo] = .success([make(1, "in_progress")])
        source.step = RunProgress(machines: ["a"], done: 8, total: 10)
        let m = monitor(source)
        await m.poll(now: now)
        // A second job started, with its own steps.
        source.step = RunProgress(machines: ["a"], done: 9, total: 30)
        await m.poll(now: now.addingTimeInterval(12))
        #expect(m.progress["1-1"]?.total == 30 && m.progress["1-1"]?.fraction == 0.8)
    }

    @Test func anyRequestCanAskForAPause() async {
        let end = Date.now.addingTimeInterval(600)
        let steps = FakeSource()
        steps.pages[repo] = .success([make(1, "in_progress")])
        steps.progressError = .rateLimited(until: end)
        let a = monitor(steps)
        await a.poll()
        #expect(a.pausedUntil == end)

        let lost = FakeSource()
        lost.pages[repo] = .success([make(1, "in_progress")])
        lost.singleError = .rateLimited(until: end)
        let b = monitor(lost)
        await b.poll()
        lost.pages[repo] = .success([])
        await b.poll(now: .now.addingTimeInterval(12))
        #expect(b.pausedUntil == end && b.active.count == 1)
    }

    @Test func repoRemovedDuringTheReadStaysOut() async {
        let source = FakeSource()
        source.pages[repo] = .success([make(1, "in_progress")])
        let m = monitor(source)
        await m.poll()
        var seen: [Change] = []
        m.onChange = { seen.append($0) }
        source.pages[repo] = .success([make(2, "in_progress")])
        source.whileFetchingSingle = { m.setRepos([]) }
        await m.poll(now: .now.addingTimeInterval(12))
        #expect(m.states.isEmpty && seen.isEmpty)
    }

    @Test func approvalDoesNotCountAsRunning() async {
        let source = FakeSource()
        source.pages[repo] = .success([make(1, "waiting")])
        let m = monitor(source)
        await m.poll()
        #expect(m.icon == .idle && m.active.count == 1)
    }
}

@Suite struct TextTests {
    @Test func repoNames() {
        #expect(Rules.repoName("exemplo") == nil)
        #expect(Rules.repoName(" https://github.com/dono/exemplo.git ") == "dono/exemplo")
        #expect(Rules.repoName("a/b/c") == nil)
        #expect(Rules.repoName("../x") == nil)
        #expect(Rules.repoName("a b") == nil)
        #expect(Rules.repoName("https://gitlab.com/dono/exemplo") == nil)
        #expect(Rules.repoName("https://github.com/dono") == nil)
    }
    @Test func anyLinkOfTheProjectWorks() {
        for link in [
            "https://github.com/dono/exemplo/pull/12/files", "https://www.github.com/dono/exemplo?tab=readme",
            "github.com/dono/exemplo#instalar", "git@github.com:dono/exemplo.git",
            "ssh://git@github.com/dono/exemplo.git", "HTTPS://GitHub.com/dono/exemplo/",
        ] { #expect(Rules.repoName(link) == "dono/exemplo", "\(link)") }
    }
    @Test func stepNames() {
        #expect(Words.step("Run actions/setup-node@49933ea") == "setup-node")
        #expect(Words.step("Post Run actions/checkout@11d5") == "Encerrando")
        #expect(Words.step("Run npm test") == "npm test")
        #expect(Words.step("Lint the changed lines") == "Lint the changed lines")
        #expect(Words.short("Install dependencies", 16) == "Install depende…")
    }
    @Test func longAgo() {
        func ago(_ days: Double) -> String { Words.ago(t0, now: t0.addingTimeInterval(days * 86400)) }
        #expect(
            [1, 59, 60, 364, 365, 800].map(ago) == [
                "há 1 dia", "há 59 dias", "há 2 meses", "há 12 meses", "há 1 ano", "há 2 anos",
            ])
    }
    @Test func times() {
        #expect(Words.duration(27) == "27 s")
        #expect(Words.duration(139) == "2 min 19 s")
        #expect(Words.duration(3840) == "1 h 4 min")
        #expect(Words.ago(t0, now: t0.addingTimeInterval(7300)) == "há 2 h")
    }
}
