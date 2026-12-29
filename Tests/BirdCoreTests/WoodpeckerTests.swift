import Foundation
import Testing

@testable import BirdCore

private let head = Head(branch: "feat/exemplo", commit: "c1", who: "ana", date: t0)

private func row(
    _ id: Int64, _ context: String, _ state: String, _ words: String, at: Double, pipeline: String = "26/1"
) -> CommitStatus {
    CommitStatus(
        id: id, context: "ci/woodpecker/\(context)", state: state, description: "Pipeline \(words)",
        link: "https://ci.example.com/repos/4/pipeline/\(pipeline)", createdAt: t0.addingTimeInterval(at))
}

private func runs(_ rows: [CommitStatus]) -> [Run] { Woodpecker.runs(rows, of: head, repo: repo, title: "Um título") }

@Suite struct WoodpeckerTests {
    @Test func readsARunFromItsStartToItsEnd() throws {
        let run = try #require(
            runs([
                row(3, "push/check", "success", "was successful", at: 62),
                row(2, "push/check", "pending", "is running", at: 2),
                row(1, "push/check", "pending", "is pending", at: 0),
            ]).first)
        #expect(run.workflow == "check" && run.branch == "feat/exemplo" && run.title == "Um título")
        #expect(run.who == "ana" && run.event == "push" && run.host == .woodpecker)
        #expect(run.isFinished && run.outcome == .success && run.duration == 60)
    }

    /// It happens: the "pending" of a run reaches GitHub a second after its "running".
    @Test func aLatePendingDoesNotPutARunBackInTheQueue() {
        let late = [
            row(1, "push/imagem", "pending", "is running", at: 2),
            row(2, "push/imagem", "pending", "is pending", at: 3),
        ]
        #expect(runs(late).first?.isRunning == true)
        #expect(runs(late + [row(3, "push/imagem", "failure", "failed", at: 9)]).first?.outcome == .failure)
    }

    @Test func tellsEachEndApart() {
        func end(_ state: String, _ words: String) -> String? {
            runs([row(1, "pr/check", state, words, at: 0)]).first?.conclusion
        }
        #expect(end("failure", "failed") == "failure")
        #expect(end("error", "failed") == "failure")
        #expect(end("error", "was canceled") == "cancelled")
        #expect(end("failure", "was rejected") == "cancelled")
        #expect(end("error", "was skipped") == "skipped")
    }

    @Test func aRunWaitingForSomeoneIsNotRunning() {
        #expect(runs([row(1, "pr/check", "pending", "is pending approval", at: 0)]).first?.isWaitingApproval == true)
        #expect(runs([row(1, "pr/check", "pending", "is pending", at: 0)]).first?.status == "queued")
    }

    @Test func eachWorkflowOfEachPipelineIsARun() {
        let all = runs([
            row(1, "cron/frota", "success", "was successful", at: 0, pipeline: "586/1"),
            row(2, "cron/frota", "success", "was successful", at: 3600, pipeline: "587/1"),
            row(3, "push/ci", "success", "was successful", at: 10, pipeline: "585/1"),
            row(4, "push/release", "success", "was successful", at: 20, pipeline: "585/2"),
        ])
        #expect(all.count == 4 && Set(all.map(\.id)).count == 4)
        // The same address has the same number the next time the app opens.
        #expect(all.first { $0.workflow == "ci" }?.runID == 8_470_514_558_243_655_212)
        // Whoever pushed last did not ask for the scheduled ones.
        #expect(all.filter(\.isScheduled).allSatisfy { $0.who == nil })
    }

    @Test func ignoresOtherToolsAndOddAddresses() {
        func status(_ context: String, _ link: String?) -> CommitStatus {
            CommitStatus(id: 1, context: context, state: "success", description: nil, link: link, createdAt: t0)
        }
        #expect(runs([status("Vercel", "https://ci.example.com/repos/4/pipeline/1")]).isEmpty)
        #expect(runs([status("ci/woodpecker/push/check", nil)]).isEmpty)
        #expect(runs([status("ci/woodpecker/push/check", "https://example.com/login")]).isEmpty)
    }

    @Test func onlyOpensGitHubAndPipelines() throws {
        func opens(_ text: String) throws -> Bool { Links.opens(try #require(URL(string: text))) }
        #expect(try opens("https://github.com/dono/exemplo/pull/1"))
        #expect(try opens("https://ci.example.com/repos/4/pipeline/26/1"))
        #expect(try opens("https://example.com/ci/repos/4/pipeline/26"))
        #expect(try !opens("http://ci.example.com/repos/4/pipeline/26/1"))
        #expect(try !opens("https://ci.example.com/repos/4/pipeline/26/1?next=x"))
        #expect(try !opens("https://ana@ci.example.com/repos/4/pipeline/26"))
        #expect(try !opens("https://example.com/"))
        #expect(try !opens("file:///repos/4/pipeline/26"))
    }

    @Test func aDeletedBranchHasNoHead() throws {
        func row(_ id: Int, _ type: String, _ branch: String, _ after: String) -> String {
            #"{"id":\#(id),"after":"\#(after)","ref":"refs/heads/\#(branch)","timestamp":"2027-01-15T08:00:00Z","activity_type":"\#(type)","actor":{"login":"ana"}}"#
        }
        let json = [
            row(4, "branch_deletion", "fix/a", "000"), row(3, "pr_merge", "main", "m2"), row(2, "push", "fix/a", "a1"),
            row(1, "push", "main", "m1"),
        ].joined(separator: ",")
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let heads = Head.list(try decoder.decode([ActivityRow].self, from: Data("[\(json)]".utf8)))
        #expect(heads.map(\.commit) == ["m2"])
    }
}

@Suite struct ScheduledSoundTests {
    private func run(_ event: String, _ status: String, _ conclusion: String?) -> Run {
        Run(
            runID: 1, repo: repo, workflow: "frota", branch: "main", status: status, conclusion: conclusion,
            startedAt: t0, updatedAt: t0, url: URL(string: "https://github.com/dono/exemplo/actions/runs/1")!,
            event: event)
    }
    /// One of them may run every hour.
    @Test func whatTheClockStartsIsOnlyHeardWhenItFails() {
        #expect(run("schedule", "in_progress", nil).cue == nil)
        #expect(run("schedule", "completed", "success").cue == nil)
        #expect(run("schedule", "completed", "failure").cue == .failed)
        #expect(run("push", "completed", "success").cue == .passed)
    }
}

/// GitHub Actions with nothing, and Woodpecker with whatever the test says.
private final class PipelineSource: RunsSource, @unchecked Sendable {
    var heads = [head]
    var rows: [CommitStatus] = []
    var asked = 0, titles = 0
    func runs(repo: String, etag: String?) async throws -> Reply<[Run]> { Reply(value: [], etag: "x") }
    func run(repo: String, id: Int64) async throws -> Reply<Run> {
        Issue.record("GitHub Actions knows nothing about this run")
        throw FetchError.notFound
    }
    func progress(repo: String, id: Int64) async throws -> Reply<RunProgress> {
        Issue.record("Woodpecker's steps are not on GitHub")
        throw FetchError.notFound
    }
    func heads(repo: String, etag: String?) async throws -> Reply<[Head]> { Reply(value: heads, etag: "h") }
    func statuses(repo: String, commit: String, etag: String?) async throws -> Reply<[CommitStatus]> {
        asked += 1
        return Reply(value: commit == "c1" ? rows : [], etag: "s")
    }
    func title(repo: String, commit: String, by who: String?) async throws -> String? {
        titles += 1
        return "Um título"
    }
}

@MainActor @Suite struct PipelineMonitorTests {
    @Test func announcesTheStartAndTheEndOnce() async {
        let source = PipelineSource()
        let monitor = Monitor(repos: [repo], source: source)
        var heard: [String] = []
        monitor.onChange = {
            switch $0 {
            case .started(let run): heard.append("started \(run.workflow)")
            case .finished(let run): heard.append("finished \(run.workflow) \(run.conclusion ?? "")")
            }
        }
        await monitor.poll(now: t0)
        #expect(heard.isEmpty && monitor.active.isEmpty)

        source.rows = [row(1, "pr/check", "pending", "is running", at: 20)]
        await monitor.poll(now: t0.addingTimeInterval(31))
        #expect(heard == ["started check"] && monitor.busyCount == 1)
        #expect(monitor.active.first?.title == "Um título")

        source.rows.append(row(2, "pr/check", "failure", "failed", at: 40))
        await monitor.poll(now: t0.addingTimeInterval(62))
        await monitor.poll(now: t0.addingTimeInterval(93))
        #expect(heard == ["started check", "finished check failure"])
        #expect(monitor.active.isEmpty && monitor.finished.count == 1 && source.titles == 1)
    }

    @Test func theFirstReadIsSilent() async {
        let source = PipelineSource()
        source.rows = [row(1, "pr/check", "success", "was successful", at: -5)]
        let monitor = Monitor(repos: [repo], source: source)
        monitor.onChange = { _ in Issue.record("nothing is news in the first read") }
        await monitor.poll(now: t0)
        #expect(monitor.finished.count == 1)
    }

    @Test func aNewPushIsNewsFromItsFirstRead() async {
        let source = PipelineSource()
        source.heads = []
        let monitor = Monitor(repos: [repo], source: source)
        var started = 0
        monitor.onChange = { if case .started = $0 { started += 1 } }
        await monitor.poll(now: t0)
        source.heads = [head]
        source.rows = [row(1, "push/check", "pending", "is running", at: 25)]
        await monitor.poll(now: t0.addingTimeInterval(31))
        #expect(started == 1)
    }

    /// A run whose server went away would count as running forever.
    @Test func aRunWithNoEndIsForgottenAfterADay() async {
        let source = PipelineSource()
        source.rows = [row(1, "pr/check", "pending", "is running", at: 0)]
        let monitor = Monitor(repos: [repo], source: source)
        await monitor.poll(now: t0.addingTimeInterval(60))
        #expect(monitor.busyCount == 1)
        await monitor.poll(now: t0.addingTimeInterval(90000))
        #expect(monitor.busyCount == 0)
    }

    /// Most projects don't have it: they shouldn't cost a request in each round.
    @Test func aProjectWithoutItIsLeftAloneOnceThePushIsOld() async {
        let source = PipelineSource()
        let monitor = Monitor(repos: [repo], source: source)
        await monitor.poll(now: t0.addingTimeInterval(1000))
        await monitor.poll(now: t0.addingTimeInterval(1100))
        await monitor.poll(now: t0.addingTimeInterval(1200))
        #expect(source.asked == 1)
    }
}
