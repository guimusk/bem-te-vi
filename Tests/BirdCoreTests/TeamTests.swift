import Foundation
import Testing

@testable import BirdCore

func event(
    _ id: String, _ who: String = "lia", _ kind: TeamEvent.Kind = .push, at date: Date = .now, repo: String = repo,
    branch: String = "main", title: String? = nil
) -> TeamEvent {
    TeamEvent(
        id: id, repo: repo, who: who, kind: kind, date: date, branch: branch, commit: "abc", title: title,
        url: URL(string: "https://github.com/dono/exemplo")!)
}

final class FakeTeam: TeamSource, @unchecked Sendable {
    var login: Result<String, FetchError> = .success("eu")
    var page: Result<[TeamEvent]?, FetchError> = .success([])
    var pullPage: [TeamEvent]? = []
    var rate: RateInfo?
    var titles: [String: String] = ["abc": "Carrinho lembra os itens"]
    var author = "lia"
    var titleError: FetchError?
    var during: (@MainActor () -> Void)?
    var reads = 0, pullReads = 0, etags: [String?] = []
    var pullError: FetchError?
    func me() async throws -> String { try login.get() }
    func activity(repo: String, etag: String?) async throws -> Reply<[TeamEvent]> {
        reads += 1
        etags.append(etag)
        await during?()
        return Reply(value: try page.get(), etag: "v\(reads)", rate: rate)
    }
    func pulls(repo: String, etag: String?) async throws -> Reply<[TeamEvent]> {
        pullReads += 1
        if let pullError { throw pullError }
        return Reply(value: pullPage)
    }
    func title(repo: String, commit: String, by who: String?) async throws -> String? {
        if let titleError { throw titleError }
        guard let title = titles[commit] else { throw FetchError.unreachable }
        if let who, who != author { return nil }
        return title
    }
}

@MainActor @Suite struct TeamMonitorTests {
    let source = FakeTeam()
    func monitor(mine: Bool = false) -> (TeamMonitor, Box) {
        let m = TeamMonitor(follows: [Follow(repo)], source: source, includeMine: mine)
        let box = Box()
        m.onNews = { box.news.append($0) }
        return (m, box)
    }
    final class Box { var news: [[TeamEvent]] = [] }

    @Test func firstReadFillsTheListInSilence() async {
        let (m, box) = monitor()
        source.page = .success([event("a1")])
        await m.poll()
        #expect(m.events.map(\.id) == ["a1"] && box.news.isEmpty)
        #expect(m.events[0].title == "Carrinho lembra os itens")
    }

    @Test func singsOnceForEachNewThing() async {
        let (m, box) = monitor()
        await m.poll()
        source.page = .success([event("a1", "lia", .merge)])
        await m.poll()
        await m.poll()
        #expect(box.news.count == 1 && box.news[0].map(\.id) == ["a1"])
        #expect(box.news[0][0].title == "Carrinho lembra os itens" && m.events[0].title == "Carrinho lembra os itens")
    }

    @Test func unchangedAnswerKeepsMemory() async {
        let (m, box) = monitor()
        source.page = .success([event("a1")])
        await m.poll()
        source.page = .success(nil)
        await m.poll()
        source.page = .success([event("a2"), event("a1")])
        await m.poll()
        #expect(source.etags == [nil, "v1", "v1"])
        #expect(box.news.map { $0.map(\.id) } == [["a2"]])
    }

    @Test func ownPushIsSilentUnlessAsked() async {
        let (m, box) = monitor()
        await m.poll()
        source.page = .success([event("a1", "EU")])
        await m.poll()
        #expect(box.news.isEmpty && m.events.isEmpty)
        // Turning it on later fills the list, but doesn't announce what is past.
        m.setIncludeMine(true)
        await m.poll()
        #expect(m.events.count == 1 && box.news.isEmpty)
        m.setIncludeMine(false)
        #expect(m.events.isEmpty)
    }

    @Test func doesNotReadBeforeKnowingWhoYouAre() async {
        let (m, _) = monitor()
        source.login = .failure(.offline)
        await m.poll()
        #expect(source.reads == 0)
    }

    @Test func wakingUpDoesNotDumpOldNews() async {
        let (m, box) = monitor()
        await m.poll()
        source.page = .success([event("a1", at: .now.addingTimeInterval(-3600))])
        await m.poll()
        #expect(box.news.isEmpty && m.events.count == 1)
    }

    @Test func errorThenRecoveryStillReportsOnce() async {
        let (m, box) = monitor()
        await m.poll()
        source.page = .failure(.unreachable)
        await m.poll()
        source.page = .success([event("a1")])
        await m.poll()
        #expect(box.news.count == 1)
    }

    @Test func missingTitleDoesNotStopTheNews() async {
        let (m, box) = monitor()
        source.titles = [:]
        await m.poll()
        source.page = .success([event("a1")])
        await m.poll()
        #expect(box.news.count == 1 && box.news[0][0].title == nil)
    }

    @Test func stopsWhenTheLimitIsNearTheEnd() async {
        let (m, _) = monitor()
        source.rate = RateInfo(limit: 5000, remaining: 20, reset: .now.addingTimeInterval(900))
        await m.poll()
        await m.poll()
        #expect(source.reads == 1)
    }

    @Test func anyRequestCanAskForAPause() async {
        let (m, box) = monitor()
        source.login = .failure(.rateLimited(until: .now.addingTimeInterval(900)))
        await m.poll()
        source.login = .success("eu")
        await m.poll()
        #expect(source.reads == 0)
        await m.poll(now: .now.addingTimeInterval(901))
        #expect(source.reads == 1)

        // A refused title pauses too, and the news still goes out.
        let later = Date.now.addingTimeInterval(1000)
        source.titleError = .rateLimited(until: later.addingTimeInterval(900))
        source.page = .success([event("a1", at: later)])
        await m.poll(now: later)
        await m.poll(now: later.addingTimeInterval(60))
        #expect(source.reads == 2 && box.news.count == 1)
    }

    @Test func pushAndPullRequestAreOneNews() async {
        let (m, box) = monitor()
        await m.poll()
        source.page = .success([event("a1", "lia", .branch, at: .now.addingTimeInterval(-5), branch: "feat/x")])
        source.pullPage = [event("p1", "lia", .pullRequest, branch: "feat/x", title: "Tela nova")]
        await m.poll()
        #expect(box.news.map { $0.map(\.id) } == [["p1"]])
    }

    @Test func newBranchDoesNotBorrowSomeoneElsesTitle() async {
        let (m, box) = monitor()
        source.author = "teo"
        await m.poll()
        source.page = .success([event("a1", "lia", .branch, branch: "feat/x")])
        await m.poll()
        #expect(box.news.first?.first?.title == nil)
    }

    @Test func settingsChangedDuringTheReadAreRespected() async {
        let (m, box) = monitor(mine: true)
        await m.poll()
        source.page = .success([event("a1", "eu")])
        source.during = { m.setIncludeMine(false) }
        await m.poll()
        #expect(box.news.isEmpty)
        source.page = .success([event("a2")])
        source.during = { m.setFollows([]) }
        await m.poll()
        #expect(box.news.isEmpty && m.events.isEmpty)
    }

    @Test func removingARepoRereadsTheOthers() async {
        let m = TeamMonitor(follows: [Follow(repo), Follow("dono/outro")], source: source)
        await m.poll()
        m.setFollows([Follow(repo)])
        await m.poll()
        #expect(source.etags.last == .some(nil))
    }

    @Test func removedRepoLeavesTheList() async {
        let (m, _) = monitor()
        source.page = .success([event("a1")])
        await m.poll()
        m.setFollows([])
        #expect(m.events.isEmpty)
    }
}

@Suite struct TeamParsingTests {
    func rows(_ json: String) throws -> [TeamEvent] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode([ActivityRow].self, from: Data(json.utf8)).compactMap { $0.event(repo: repo) }
    }
    func row(_ type: String, ref: String = "refs/heads/fix/exemplo", who: String? = "lia", account: String = "User")
        -> String
    {
        let actor = who.map { "{\"login\":\"\($0)\",\"type\":\"\(account)\"}" } ?? "null"
        return
            "[{\"id\":7,\"after\":\"abc\",\"before\":\"000\",\"ref\":\"\(ref)\",\"timestamp\":\"2027-01-15T08:00:00Z\",\"activity_type\":\"\(type)\",\"actor\":\(actor)}]"
    }

    @Test func kinds() throws {
        for (text, kind) in [
            ("push", TeamEvent.Kind.push), ("force_push", .forcePush), ("branch_creation", .branch),
            ("pr_merge", .merge),
        ] {
            let found = try rows(row(text))
            #expect(found.first?.kind == kind && found.first?.branch == "fix/exemplo")
        }
        #expect(try rows(row("branch_deletion")).isEmpty)
        #expect(try rows(row("alguma_coisa_nova")).isEmpty)
    }
    @Test func ignoresRobotsTagsAndMergeQueue() throws {
        #expect(try rows(row("push", who: "renovate[bot]")).isEmpty)
        #expect(try rows(row("push", who: "Copilot", account: "Bot")).isEmpty)
        #expect(try rows(row("push", who: nil)).isEmpty)
        #expect(try rows(row("push", ref: "refs/tags/v1")).isEmpty)
        #expect(try rows(row("push", ref: "refs/heads/gh-readonly-queue/main/pr-1")).isEmpty)
    }
    @Test func mergeQueueIsNewsEvenIfARobotSignsIt() throws {
        let found = try rows(
            row("merge_queue_merge", ref: "refs/heads/main", who: "github-merge-queue[bot]", account: "Bot"))
        #expect(found.first?.kind == .merge && found.first?.who == "Fila de merge")
    }
    @Test func digestJoinsOnlyTheSameWork() {
        let a = event("1", "lia", .branch, at: t0, branch: "x")
        let b = event("2", "lia", .pullRequest, at: t0.addingTimeInterval(20), branch: "x")
        let fix = event("3", "lia", .push, at: t0.addingTimeInterval(60), branch: "x")
        #expect(Team.digest([fix, b, a]).map(\.id) == ["2"])
        let late = event("4", "lia", .push, at: t0.addingTimeInterval(5000), branch: "x")
        #expect(Team.digest([late, b, a]).map(\.id) == ["2", "4"])
        let other = event("5", "teo", .push, at: t0, branch: "x")
        #expect(Team.digest([a, other]).count == 2)
        #expect(
            Team.digest([event("6", "lia", .merge, at: t0), event("7", "lia", .merge, at: t0.addingTimeInterval(5))])
                .count == 2)
    }
    @Test func headlines() {
        #expect(Team.headline([]) == nil)
        let one = Team.headline([event("1", "lia", .merge, title: "Tela nova")])
        #expect(one?.title == "lia fez merge" && one?.body == "Tela nova · exemplo")
        #expect(Team.headline([event("1"), event("2")])?.title == "lia: 2 novidades")
        #expect(Team.headline([event("1"), event("2", "teo")])?.title == "lia e teo: 2 novidades")
        #expect(
            Team.headline([event("1"), event("2", "teo"), event("3", "nara")])?.title
                == "lia e mais 2 pessoas: 3 novidades")
    }
}

@Suite struct SongTests {
    private func ask(
        _ rules: inout SongRules, _ after: Double, _ works: Set<String> = ["a"], on: Bool = true, call: Bool = false
    ) -> SongRules.Answer {
        rules.ask(works: works, now: t0.addingTimeInterval(after), soundOn: on, inCall: call)
    }

    @Test func sameWorkSingsOnceInFiveMinutes() {
        var rules = SongRules()
        // Reads every minute, as in real use.
        #expect([0, 60, 120, 180].map { ask(&rules, $0) } == [.sing, .quiet, .quiet, .quiet])
        #expect(ask(&rules, 301) == .sing)
    }
    @Test func someoneElseStillSings() {
        var rules = SongRules()
        #expect(ask(&rules, 0) == .sing)
        #expect(ask(&rules, 5, ["b"]) == .quiet)
        #expect(ask(&rules, 60, ["a", "b"]) == .sing)
    }
    @Test func quietInCallsAndWhenTurnedOff() {
        var rules = SongRules()
        #expect(ask(&rules, 0, call: true) == .quiet)
        #expect(ask(&rules, 0, on: false) == .quiet)
        // Staying quiet doesn't use up the turn.
        #expect(ask(&rules, 0) == .sing)
    }
    @Test func clockGoingBackDoesNotMuteForever() {
        var rules = SongRules()
        _ = ask(&rules, 0)
        #expect(ask(&rules, -3600) == .sing)
    }
}
