import Foundation
import Testing

@testable import BirdCore

private let calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
    return calendar
}()

/// That time, so many days from Tuesday, March 10.
private func at(_ day: Int, _ clock: String = "12:00") -> Date {
    let parts = clock.split(separator: ":").compactMap { Int($0) }
    return calendar.date(from: DateComponents(year: 2026, month: 3, day: 10 + day, hour: parts[0], minute: parts[1]))!
}
private let now = at(0, "17:30")

private func effort(
    _ id: String, _ date: Date, mine: Bool = true, repo: String = "aurora/web", kind: Effort.Kind = .other
) -> Effort { Effort(id: id, repo: repo, date: date, isMine: mine, kind: kind, calendar: calendar) }

@Suite struct AnalyticsNumbersTests {
    @Test func theTitleTellsTheKind() {
        #expect(Effort.Kind(title: "feat(cart): keep the items") == .feature)
        #expect(Effort.Kind(title: "fix!: total with discount") == .fix)
        #expect(Effort.Kind(title: "Docs: new index") == .text)
        #expect(Effort.Kind(title: "chore(deps): update") == .upkeep)
        #expect(Effort.Kind(title: "Tela nova: carrinho") == .other && Effort.Kind(title: "") == .other)
    }

    @Test(arguments: [(Period.month, 30), (.quarter, 13), (.year, 13)])
    func columnsAreWholeAndEndToday(period: Period, count: Int) throws {
        let columns = period.columns(now: now, calendar: calendar)
        #expect(columns.count == count)
        #expect(columns.last?.end == calendar.startOfDay(for: at(1)))
        for (a, b) in zip(columns, columns.dropFirst()) { #expect(a.end == b.start) }
    }

    @Test func aDateFallsInItsColumn() {
        let slots = Slots(Period.quarter.columns(now: now, calendar: calendar))
        #expect(slots[now] == 12 && slots[at(-6, "00:00")] == 12 && slots[at(-7, "23:59")] == 11)
        #expect(slots[at(-90, "00:00")] == 0 && slots[at(-91)] == nil && slots[at(1)] == nil)
    }

    @Test func aWeekendNeitherCountsNorBreaksTheRow() {
        // Thursday to Tuesday, with nothing on the weekend. Today is still at zero.
        var counts: [Date: Int] = [:]
        for day in [-5, -4, -1] { counts[calendar.startOfDay(for: at(day))] = 3 }
        let year = YearBoard(counts: counts, before: 6, now: now, calendar: calendar)
        #expect(year.days.count == 365 && year.total == 9 && year.active == 3)
        #expect(year.streak == 3 && year.growth == 50 && year.months.count == 12)
        #expect(year.level(0) == 0 && year.level(1) >= 1 && year.level(3) == 4)
    }

    @Test func anEmptyYearComparesWithNothing() {
        let year = YearBoard(counts: [:], before: 0, now: now, calendar: calendar)
        #expect(year.total == 0 && year.best == nil && year.growth == nil && year.streak == 0)
    }

    @Test func rhythmCountsOnlyTheScope() {
        let all = [
            effort("a", at(0, "09:10")), effort("b", at(0, "09:50")), effort("c", at(-3, "22:00")),
            effort("d", at(0, "15:00"), mine: false), effort("e", at(0, "15:10"), repo: "aurora/api"),
            effort("f", at(-40, "09:00")),
        ]
        let mine = RhythmBoard(all, scope: Scope(repo: "aurora/web"), period: .month, now: now, calendar: calendar)
        #expect(mine.total == 3 && mine.grid[2][9] == 2 && mine.grid[6][22] == 1)
        #expect(mine.topHour == 9 && mine.topDay == 2 && mine.weekend == 33 && mine.columns.last == 2)
        let team = RhythmBoard(all, scope: Scope(who: .everyone), period: .quarter, now: now, calendar: calendar)
        #expect(team.total == 6)
        let none = RhythmBoard([], scope: Scope(), period: .month, now: now, calendar: calendar)
        #expect(none.topHour == nil && none.weekend == 0 && none.level(0) == 0)
    }

    @Test func projectsAndKindsAddUp() {
        let all = [
            effort("a", at(0), kind: .fix), effort("b", at(0), kind: .fix), effort("c", at(-1), kind: .feature),
            effort("d", at(0), repo: "aurora/api", kind: .other), effort("e", at(0), repo: "aurora/api", kind: .other),
            effort("f", at(0), repo: "aurora/api", kind: .other), effort("g", at(0), repo: "aurora/api", kind: .other),
        ]
        let board = ProjectsBoard(all, scope: Scope(), period: .month, now: now, calendar: calendar)
        #expect(board.projects.map(\.key) == ["aurora/api", "aurora/web"] && board.projects.map(\.count) == [4, 3])
        #expect(board.kinds.map(\.key) == [.fix, .feature, .other] && board.total == 7)
        #expect(board.columns["aurora/web"]?.suffix(2) == [1, 2])
        let day = YearBoard.projects(of: calendar.startOfDay(for: now), in: all, scope: Scope())
        #expect(day.map(\.count) == [4, 2])
    }

    @Test func onlyRunsThatPassedOrFailedCount() {
        func run(_ id: Int64, _ outcome: Run.Outcome, _ seconds: Double, mine: Bool = true) -> RunFact {
            RunFact(
                id: id, repo: "Aurora/web", started: at(0, "0\(id):00"), seconds: seconds, outcome: outcome,
                isMine: mine)
        }
        let runs = [
            run(1, .success, 60), run(2, .failure, 120), run(3, .success, 600), run(4, .cancelled, 5),
            run(5, .failure, 90, mine: false),
        ]
        let board = RunsBoard(runs, scope: Scope(), period: .month, now: now, calendar: calendar)
        #expect(
            board.passed == 2 && board.failed == 1 && board.rate == 66 && board.seconds == 120 && board.spent == 780)
        #expect(board.columns.last?.seconds == 120 && board.columns.first?.seconds == nil)
        let team = RunsBoard(runs, scope: Scope(who: .everyone), period: .month, now: now, calendar: calendar)
        #expect(team.failures.map(\.id) == [5, 2] && team.seconds == 105)
        #expect(RunsBoard([], scope: Scope(), period: .year, now: now, calendar: calendar).rate == nil)
    }

    @Test func aMergeCountsWhenItHappened() {
        func pull(_ id: String, _ opened: Date, _ merged: Date?) -> PullFact {
            PullFact(id: id, repo: "aurora/web", opened: opened, merged: merged, isMine: true)
        }
        let pulls = [
            pull("a", at(0, "09:00"), at(0, "09:30")), pull("b", at(-40), at(-1)), pull("c", at(-2), nil),
            pull("d", at(-1, "10:00"), at(-1, "12:00")),
        ]
        let board = PullsBoard(pulls, scope: Scope(), period: .month, now: now, calendar: calendar)
        #expect(board.opened == 3 && board.merged == 3 && board.unmerged == 1 && board.wait == 7200)
        #expect(board.waits.map(\.count) == [1, 1, 0, 0, 1])
        #expect(board.columns.last == PullsBoard.Column(opened: 1, merged: 1))
    }
}

/// A made-up GitHub, with pages of two.
private final class FakeAnalytics: AnalyticsSource, @unchecked Sendable {
    var commits: [String: [Effort]] = [:], tipsNow: [String: String] = [:]
    var broken: Set<String> = [], most = Int.max, rate: RateInfo?
    var asked: [[EffortAsk]] = [], pullAsks: [PullAsk] = [], runAsks: [(String, Date, Date)] = []
    var runRows: [(id: Int64, created: Date, done: Bool)] = [], pullRows: [(id: String, updated: Date)] = []

    func me() async throws -> String { "eu" }
    func tips(_ repos: [String]) async throws -> Reply<[String: String]> { Reply(value: tipsNow, rate: rate) }
    func profile(from: Date, before: Date, to: Date) async throws -> Reply<ProfileYear> {
        Reply(value: ProfileYear(counts: ["2026-03-10": 7, "2026-03-09": 2], before: 3))
    }
    func efforts(_ asks: [EffortAsk], me: String) async throws -> Reply<[EffortAsk: EffortPage]> {
        asked.append(asks)
        if asks.count > most { throw FetchError.server(502) }
        var pages: [EffortAsk: EffortPage] = [:]
        for ask in asks where !broken.contains(ask.repo) {
            let all = (commits[ask.repo] ?? []).sorted { $0.day > $1.day }
            let here = all.filter { ask.days.start <= $0.day && $0.day < ask.days.end }
            let from = ask.cursor.flatMap { Int($0) } ?? 0
            pages[ask] = EffortPage(
                efforts: Array(here.dropFirst(from).prefix(2)), next: from + 2 < here.count ? "\(from + 2)" : nil,
                older: all.first { $0.day < ask.days.start }?.day)
        }
        return Reply(value: pages, rate: rate)
    }
    func pullFacts(_ asks: [PullAsk], me: String) async throws -> Reply<[PullAsk: PullPage]> {
        pullAsks += asks
        let rows = pullRows.sorted { $0.updated > $1.updated }
        return Reply(
            value: Dictionary(
                uniqueKeysWithValues: asks.map { ask in
                    let from = ask.cursor.flatMap { Int($0) } ?? 0
                    let page = rows.dropFirst(from).prefix(2)
                    let pulls = page.map {
                        PullFact(id: $0.id, repo: ask.repo, opened: $0.updated, merged: nil, isMine: true)
                    }
                    let next = from + 2 < rows.count ? "\(from + 2)" : nil
                    return (ask, PullPage(pulls: pulls, next: next, oldest: page.last?.updated))
                }))
    }
    func runFacts(repo: String, from: Date, to: Date, me: String) async throws -> Reply<RunFactsPage> {
        runAsks.append((repo, from, to))
        if broken.contains(repo) { throw FetchError.notFound }
        let here = runRows.filter { from <= $0.created && $0.created <= to }.sorted { $0.created > $1.created }
        let page = here.prefix(2)
        return Reply(
            value: RunFactsPage(
                facts: page.filter(\.done).map {
                    RunFact(id: $0.id, repo: repo, started: $0.created, seconds: 60, outcome: .success, isMine: true)
                },
                next: here.count > 2 ? page.last?.created : nil, going: page.filter { !$0.done }.map(\.created).min()),
            rate: rate)
    }
    func progress(repo: String, id: Int64) async throws -> Reply<RunProgress> {
        if id == 9 { throw FetchError.notFound }
        let job = Job(name: "check", status: "completed", conclusion: "failure", step: id == 1 ? "Testes" : nil)
        return Reply(value: RunProgress(machines: [], jobs: [job]))
    }
}

@MainActor @Suite struct AnalyticsReaderTests {
    private let source = FakeAnalytics()
    private func reader(_ repos: [String] = ["Aurora/web", "aurora/api"]) -> AnalyticsReader {
        AnalyticsReader(repos: repos, source: source, calendar: calendar)
    }

    @Test func readsEveryPageAndSkipsWhatIsEmpty() async {
        source.commits["Aurora/web"] = (0..<5).map { effort("w\($0)", at(-$0 / 2)) } + [effort("old", at(-300))]
        source.commits["aurora/api"] = [effort("a", at(-1), repo: "aurora/api")]
        let reader = reader()
        let since = Period.year.start(now: now, calendar: calendar)
        #expect(!reader.has(.efforts(since: since)))
        await reader.load(.efforts(since: since), now: now)
        #expect(reader.efforts.count == 7 && reader.progress == 1 && reader.trouble == nil)
        #expect(blocksAsked(of: "aurora/api") == 1 && blocksAsked(of: "Aurora/web") < 14)
    }
    private func blocksAsked(of repo: String) -> Int {
        // The first request already goes out with several blocks. What follows leaves out the empty ones.
        Set(source.asked.dropFirst().joined().filter { $0.repo == repo }.map(\.days.start)).count
            + (repo == "aurora/api" ? 1 : 0)
    }

    @Test func readsAgainOnlyWhatChanged() async {
        source.tipsNow = ["Aurora/web": "1", "aurora/api": "1"]
        source.commits["Aurora/web"] = [effort("a", at(0))]
        let reader = reader()
        let need = AnalyticsReader.Need.efforts(since: at(-1))
        await reader.load(need, now: now)
        source.asked = []
        source.commits["Aurora/web"]?.append(effort("b", at(0)))
        await reader.load(need, now: now.addingTimeInterval(30))
        #expect(source.asked.isEmpty && reader.efforts.count == 1)
        source.tipsNow["Aurora/web"] = "2"
        await reader.load(need, now: now.addingTimeInterval(300))
        #expect(source.asked.joined().allSatisfy { $0.repo == "Aurora/web" } && reader.efforts.count == 2)
    }

    @Test func asksForLessWhenGitHubCannotTakeIt() async {
        source.most = 1
        source.commits["Aurora/web"] = [effort("a", at(0))]
        let reader = reader()
        await reader.load(.efforts(since: at(-1)), now: now)
        #expect(reader.efforts.count == 1 && reader.trouble == nil)
    }

    @Test func aProjectOutOfReachIsToldApart() async {
        source.broken = ["aurora/api"]
        source.commits["Aurora/web"] = [effort("a", at(0))]
        let reader = reader()
        await reader.load(.efforts(since: at(-60)), now: now)
        #expect(reader.missing(for: .efforts(since: at(-60))) == ["aurora/api"] && reader.efforts.count == 1)
        await reader.load(.runs(since: at(-5)), now: now)
        #expect(reader.missing(for: .runs(since: at(-5))) == ["aurora/api"] && reader.has(.runs(since: at(-5))))
    }

    @Test func givesWayWhenTheLimitIsLow() async {
        let reset = Date.now.addingTimeInterval(900)
        source.rate = RateInfo(limit: 5000, remaining: 900, reset: reset)
        let reader = reader()
        await reader.load(.runs(since: at(-5)), now: now)
        #expect(reader.trouble == .rateLimited(until: reset))
    }

    @Test func theSameCommitInTwoProjectsCountsOnce() async {
        source.commits["Aurora/web"] = [effort("a", at(0))]
        source.commits["aurora/api"] = [effort("a", at(0), repo: "aurora/api")]
        let reader = reader()
        await reader.load(.day(at(0)), now: now)
        #expect(reader.efforts.map(\.repo) == ["aurora/web"])
        reader.setRepos(["aurora/api"])
        #expect(reader.efforts.map(\.repo) == ["aurora/api"])
    }

    @Test func runsGoOnFromWhereTheyStopped() async {
        source.runRows = (1...7).map { ($0, at(-Int($0)), $0 != 2) }
        let reader = reader(["aurora/web"])
        await reader.load(.runs(since: at(-4, "00:00")), now: now)
        #expect(Set(reader.runs.map(\.id)) == [1, 3, 4])
        source.runAsks = []
        await reader.load(.runs(since: at(-9)), now: now.addingTimeInterval(30))
        #expect(Set(reader.runs.map(\.id)) == [1, 3, 4, 5, 6, 7])
        #expect(source.runAsks.allSatisfy { $0.2 <= at(-3) })
        // The one still going is read again, and so is what came after.
        source.runRows[1].done = true
        source.runRows.append((8, at(0, "17:31"), true))
        await reader.load(.runs(since: at(-9)), now: now.addingTimeInterval(600))
        #expect(reader.runs.count == 8)
    }

    @Test func pullsGoOnFromWhereTheyStopped() async {
        source.pullRows = (1...7).map { ("p\($0)", at(-$0)) }
        let reader = reader(["aurora/web"])
        await reader.load(.pulls(since: at(-3, "00:00")), now: now)
        #expect(reader.pulls.count == 4 && reader.has(.pulls(since: at(-3))) && !reader.has(.pulls(since: at(-6))))
        source.pullAsks = []
        await reader.load(.pulls(since: at(-90)), now: now.addingTimeInterval(30))
        #expect(source.pullAsks.first?.cursor == "4" && reader.pulls.count == 7 && reader.has(.pulls(since: at(-300))))
        source.pullRows.append(("new", at(0, "17:31")))
        source.pullAsks = []
        await reader.load(.pulls(since: at(-90)), now: now.addingTimeInterval(600))
        #expect(reader.pulls.count == 8 && source.pullAsks.count == 1)
    }

    @Test func tellsWhereEachFailureStopped() async {
        let reader = reader()
        let runs = [Int64(1), 2, 9].map {
            RunFact(id: $0, repo: "aurora/web", started: now, seconds: 1, outcome: .failure, isMine: true)
        }
        await reader.load(.steps(runs), now: now)
        #expect(reader.steps == [1: "Testes", 2: "check", 9: ""] && reader.has(.steps(runs)))
    }

    @Test func theProfileComesByDay() async {
        let reader = reader([])
        await reader.load(.profile, now: now)
        #expect(reader.profile?.counts == [at(0, "00:00"): 7, at(-1, "00:00"): 2] && reader.profile?.before == 3)
    }
}

@Suite struct AnalyticsAnswersTests {
    private func read<T: Decodable & Sendable>(_ json: String) throws -> T {
        let url = URL(string: "https://api.github.com")!
        let http = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        let reply: Reply<T> = try GitHubClient.read(http, Data(json.utf8))
        return try #require(reply.value)
    }
    private let days = DateInterval(start: at(-28, "00:00"), end: at(0, "00:00"))

    @Test func namesNeverGoInsideTheQuestion() {
        let query = CommitsQuery.efforts([
            EffortAsk(repo: "aurora/web", days: days), EffortAsk(repo: "aurora/api", days: days, cursor: "abc"),
        ])
        #expect(!query.query.contains("aurora") && query.variables["n1"] == "api" && query.variables["c1"] == "abc")
        #expect(query.query.contains("$s0: GitTimestamp!") && query.query.contains("$c1: String!"))
        #expect(query.variables["b0"] != nil && query.variables["b1"] == nil)
        #expect(!CommitsQuery.pulls([PullAsk(repo: "aurora/web")]).query.contains("aurora"))
    }

    @Test func leavesOutMergesAndBots() throws {
        let answer: EffortsAnswer = try read(
            """
            {"data":{"p0":{"defaultBranchRef":{"target":{"page":{"pageInfo":{"hasNextPage":true,"endCursor":"x"},"nodes":[
            {"oid":"1","messageHeadline":"fix: a","authoredDate":"2026-03-01T12:00:00Z","committedDate":"2026-03-01T15:00:00Z","parents":{"totalCount":1},"author":{"name":"E","user":{"login":"Eu"}}},
            {"oid":"2","messageHeadline":"Merge","committedDate":"2026-03-01T15:00:00Z","parents":{"totalCount":2},"author":{"name":"E","user":{"login":"eu"}}},
            {"oid":"3","messageHeadline":"chore: b","committedDate":"2026-03-01T15:00:00Z","parents":{"totalCount":1},"author":{"name":"dependabot[bot]","user":null}},
            {"oid":"4","messageHeadline":"b","authoredDate":"2026-02-01T12:00:00Z","committedDate":"2026-03-02T15:00:00Z","parents":{"totalCount":1},"author":{"name":"L","user":null}}
            ]},"older":{"nodes":[{"committedDate":"2026-01-02T00:00:00Z"}]}}}},"p1":{"defaultBranchRef":null},"p2":null}}
            """)
        let asks = ["aurora/web", "aurora/vazio", "aurora/sem-acesso"].map { EffortAsk(repo: $0, days: days) }
        let pages = try answer.pages(asks, me: "eu", rate: nil, calendar: calendar)
        let page = try #require(pages[asks[0]])
        #expect(page.efforts.map(\.id) == ["1", "4"] && page.efforts.map(\.isMine) == [true, false])
        #expect(page.efforts[0].hour == 9 && page.efforts[0].kind == .fix && page.efforts[1].hour == 12)
        #expect(page.next == "x" && page.older != nil)
        #expect(pages[asks[1]]?.efforts.isEmpty == true && pages[asks[2]] == nil)
    }

    @Test func readsPullsAndRuns() throws {
        let pulls: PullsAnswer = try read(
            """
            {"data":{"p0":{"pullRequests":{"pageInfo":{"hasNextPage":false,"endCursor":"x"},"nodes":[
            {"id":"a","createdAt":"2026-03-01T12:00:00Z","mergedAt":null,"updatedAt":"2026-03-02T12:00:00Z","author":{"login":"eu"}},
            {"id":"b","createdAt":"2026-03-01T12:00:00Z","mergedAt":null,"updatedAt":"2026-03-01T12:00:00Z","author":{"login":"renovate[bot]"}}]}}}}
            """)
        let ask = PullAsk(repo: "aurora/web")
        let page = try #require(try pulls.pages([ask], me: "Eu", rate: nil)[ask])
        #expect(page.pulls.map(\.id) == ["a"] && page.pulls[0].isMine && page.next == nil && page.oldest != nil)

        let rows: RunRows = try read(
            """
            {"workflow_runs":[
            {"id":1,"status":"completed","conclusion":"failure","created_at":"2026-03-01T12:00:00Z","run_started_at":"2026-03-01T13:00:00Z","updated_at":"2026-03-01T13:02:00Z","actor":{"login":"lia"}},
            {"id":2,"status":"in_progress","conclusion":null,"created_at":"2026-03-01T11:00:00Z","updated_at":"2026-03-01T13:02:00Z","actor":null}]}
            """)
        let runs = rows.page(repo: "aurora/web", to: now, me: "eu")
        #expect(runs.facts.map(\.seconds) == [120] && runs.facts[0].outcome == .failure && !runs.facts[0].isMine)
        #expect(runs.next == nil && runs.going != nil)
    }

    @Test func theLimitInsideAnAnswerIsNoticed() {
        let answer = PullsAnswer(data: nil, errors: [GraphAnswer.Problem(type: "RATE_LIMITED")])
        #expect(throws: FetchError.self) { try answer.pages([], me: "eu", rate: nil) }
        #expect(throws: FetchError.badResponse) { try ProfileAnswer(data: nil, errors: nil).year(rate: nil) }
    }
}
