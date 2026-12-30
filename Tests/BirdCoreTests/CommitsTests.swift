import Foundation
import Testing

@testable import BirdCore

private let zone = TimeZone(identifier: "America/Sao_Paulo")!
private let calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    return calendar
}()
/// A Tuesday, half past five in the afternoon.
private let now = at(0, "17:30")

/// That time, so many days from the Tuesday.
private func at(_ day: Int, _ clock: String) -> Date {
    let parts = clock.split(separator: ":").compactMap { Int($0) }
    let base = DateComponents(year: 2026, month: 3, day: 10 + day, hour: parts[0], minute: parts[1])
    return calendar.date(from: base)!
}
private func commit(_ id: String, _ who: String?, _ date: Date, _ repo: String = "aurora/web") -> Commit {
    Commit(id: id, repo: repo, who: who, date: date)
}
private let follows = [Follow("aurora/web"), Follow("Aurora/api")]

@Suite struct CommitsBoardTests {
    let histories: [String: CommitHistory] = [
        "aurora/web": CommitHistory(
            tip: "1",
            commits: [
                commit("a", "Eu", at(0, "09:10")), commit("b", "lia", at(0, "10:00")),
                commit("c", "eu", at(0, "17:20")), commit("d", nil, at(0, "11:00")),
                commit("e", "eu", at(-1, "08:00")), commit("f", "eu", at(-1, "20:00")),
                commit("g", "lia", at(-7, "10:00")), commit("h", "joao", at(-2, "10:00")),
            ]),
        "aurora/api": CommitHistory(
            tip: "2",
            commits: [
                commit("i", "joao", at(0, "12:00"), "Aurora/api"), commit("a", "eu", at(0, "09:10"), "Aurora/api"),
            ]),
        "eu/receitas": CommitHistory(
            tip: "3",
            commits: [
                commit("j", "eu", at(0, "07:00"), "eu/receitas"), commit("k", "ana", at(0, "07:00"), "eu/receitas"),
                commit("b", "lia", at(0, "10:00"), "eu/receitas"),
            ]),
    ]
    func board(_ change: (inout CommitsChoice) -> Void = { _ in }) -> CommitsBoard {
        var choice = CommitsChoice()
        change(&choice)
        return CommitsBoard(
            histories: histories, choice: choice, me: "eu", follows: follows, now: now, calendar: calendar)
    }

    @Test func totalCountsEveryoneOnceAndOnlyToday() {
        let all = board()
        #expect(all.total == 5 && all.rows[0].minutes == [550, 600, 660, 720, 1040])
        #expect(all.past == [480, 1200] && all.phrase == "4 a mais que ontem a esta hora")
        #expect(all.scope == nil && all.now == 1050)
    }

    @Test func onlyMineAgainstLastWeek() {
        let mine = board {
            $0.who = .me
            $0.against = .week
        }
        #expect(mine.total == 2 && mine.past == [] && mine.phrase == "2 a mais que terça passada a esta hora")
        #expect(mine.people.isEmpty && mine.projects.map(\.count) == [2, 0])
        let alone = board {
            $0.who = .me
            $0.against = .nothing
        }
        #expect(alone.past == nil && alone.phrase == "Último às 17:20")
    }

    @Test func teammatesAreOnlyTheOnesPicked() {
        let team = board {
            $0.who = .team
            $0.setMate("lia", true)
            $0.setMate("Bia", true)
        }
        #expect(team.rows.map(\.name) == ["você", "Bia", "lia"] && team.rows.map(\.minutes.count) == [2, 0, 1])
        #expect(team.rows.map(\.isMe) == [true, false, false])
        #expect(team.total == 3 && team.past == nil && team.phrase == "3 pessoas")
    }

    @Test func partsAddUpToTheTotal() {
        let all = board()
        #expect(all.people.map(\.name) == ["você", "joao", "lia", "sem conta ligada"])
        #expect(all.people.map(\.count) == [2, 1, 1, 1] && all.people.map(\.before) == [1, 0, 0, 0])
        #expect(all.projects.map(\.name) == ["web", "api"] && all.projects.map(\.count) == [4, 1])
    }

    @Test func oneProjectAndWhatIsOutside() {
        let api = board { $0.pick("aurora/api", of: follows) }
        #expect(api.scope == "em api" && api.phrase.hasPrefix("Em api, "))
        // The same commit is in both projects: it stays with the first of the list.
        #expect(api.total == 1)
        // Outside the list, only the person's own.
        let out = board { $0.setOutside(true) }
        #expect(out.total == 6 && out.projects.last?.name == "Fora da lista" && out.projects.last?.count == 1)
    }

    @Test func likeGitHubAddsMergesAndWhatWasOpened() {
        var all = histories
        all["aurora/web"]?.commits += [
            Commit(id: "m", repo: "aurora/web", who: "eu", date: at(0, "13:00"), kind: .merge),
            Commit(id: "n", repo: "aurora/web", who: "lia", date: at(0, "13:00"), kind: .merge),
        ]
        let opened = [
            Commit(id: "p", repo: "aurora/web", who: "eu", date: at(0, "14:00"), kind: .opened),
            Commit(id: "q", repo: "eu/outro", who: "eu", date: at(-1, "14:00"), kind: .opened),
        ]
        func board(_ who: CommitsChoice.Who, _ change: (inout CommitsChoice) -> Void = { _ in }) -> CommitsBoard {
            var choice = CommitsChoice()
            choice.who = who
            choice.likeGitHub = true
            change(&choice)
            return CommitsBoard(
                histories: all, opened: opened, choice: choice, me: "eu", follows: follows, now: now,
                calendar: calendar)
        }
        // Two commits on the list, one outside it, a merge and a pull request.
        let mine = board(.me)
        #expect(mine.total == 5 && mine.past?.count == 3 && mine.words(1) == "1 contribuição")
        #expect(mine.projects.map(\.name) == ["web", "api", "Fora da lista"])
        #expect(mine.projects.map(\.count) == [4, 0, 1])
        #expect(board(.me) { $0.pick("aurora/web", of: follows) }.total == 4)
        // It is about the person: the total and the teammates stay as they were.
        #expect(board(.all).total == 5 && board(.all).words(2) == "2 commits")
        #expect(board(.team) { $0.setMate("lia", true) }.rows.map(\.minutes.count) == [2, 1])
    }

    @Test func withoutKnowingWhoYouAreNothingIsYours() {
        var choice = CommitsChoice()
        choice.who = .me
        choice.setOutside(true)
        let board = CommitsBoard(
            histories: histories, choice: choice, me: nil, follows: follows, now: now, calendar: calendar)
        #expect(board.total == 0)
    }

    @Test func daysAndWords() {
        let day = CommitDay.weekBefore.interval(now: now, calendar: calendar)
        #expect(day.start == at(-7, "00:00") && day.end == at(-6, "00:00"))
        #expect(CommitsBoard.weekBefore(1).0 == "domingo passado" && CommitsBoard.weekBefore(7).0 == "sábado passado")
        #expect(CommitsBoard.weekBefore(2) == ("segunda passada", "segunda"))
        #expect(CommitsBoard.hours([0, 59, 60, 1439])[0] == 2 && CommitsBoard.hours([1439])[23] == 1)
        #expect(CommitsBoard.clock(65) == "01:05")
    }
}

@Suite struct CommitsChoiceTests {
    @Test func firstClickLeavesOnlyThatProject() {
        var choice = CommitsChoice()
        choice.pick("aurora/web", of: follows)
        #expect(choice.counted(follows) == ["aurora/web"])
        choice.pick("aurora/api", of: follows)
        #expect(choice.only.isEmpty)
        choice.pick("aurora/web", of: follows)
        choice.pick("aurora/web", of: follows)
        #expect(choice.counted(follows).count == 2)
    }

    @Test func settingsKeepAtLeastOneProject() {
        var choice = CommitsChoice()
        choice.setCounting("aurora/web", false, of: follows)
        choice.setCounting("aurora/api", false, of: follows)
        #expect(choice.counted(follows) == ["aurora/api"])
        // It left the list: the choice made of it is worth nothing.
        #expect(choice.counted([Follow("aurora/web")]) == ["aurora/web"])
    }

    @Test func outsideComesAndGoes() {
        var choice = CommitsChoice()
        choice.pick("aurora/web", of: follows)
        choice.setOutside(true)
        #expect(choice.counted(follows) == ["aurora/web", "*"])
        choice.setOutside(false)
        #expect(choice.counted(follows) == ["aurora/web"])
    }

    @Test func matesHaveALimitAndIgnoreCase() {
        var choice = CommitsChoice()
        for name in ["a", "b", "c", "d", "e"] { choice.setMate(name, true) }
        #expect(choice.mates.count == 4 && !choice.has(mate: "e") && choice.has(mate: "A"))
        choice.setMate("A", false)
        #expect(choice.mates == ["b", "c", "d"])
        choice.who = .team
        choice.reset()
        #expect(choice.mates == ["b", "c", "d"] && choice.who == .all)
    }

    @Test func savedAndReadBackEvenFromAnotherVersion() throws {
        var choice = CommitsChoice()
        choice.style = .hours
        choice.setMate("lia", true)
        let data = try JSONEncoder().encode(choice)
        #expect(try JSONDecoder().decode(CommitsChoice.self, from: data) == choice)
        let odd = Data(#"{"style":"pizza","who":"me"}"#.utf8)
        let read = try JSONDecoder().decode(CommitsChoice.self, from: odd)
        #expect(read.style == .climb && read.who == .me && read.isShown)
    }
}

private final class FakeCommits: CommitsSource, @unchecked Sendable {
    var tipsNow = ["aurora/web": "1", "Aurora/api": "2"]
    var asked: [[String]] = [], tipReads = 0, found: [String] = []
    var error: FetchError?, broken: Set<String> = [], rate: RateInfo?
    func me() async throws -> String { "eu" }
    func tips(_ repos: [String]) async throws -> Reply<[String: String]> {
        tipReads += 1
        if let error { throw error }
        return Reply(value: tipsNow.filter { repos.contains($0.key) && !broken.contains($0.key) }, rate: rate)
    }
    func histories(_ repos: [String], days: [DateInterval]) async throws -> Reply<[String: CommitHistory]> {
        asked.append(repos)
        if let error { throw error }
        let read = repos.filter { !broken.contains($0) }.map { repo in
            (repo, CommitHistory(tip: tipsNow[repo] ?? "", commits: [], people: ["lia", "eu"]))
        }
        return Reply(value: Dictionary(uniqueKeysWithValues: read), rate: rate)
    }
    var openedNow: [Commit] = [], openedError: FetchError?
    func opened(by me: String, days: [DateInterval]) async throws -> Reply<[Commit]> {
        if let openedError { throw openedError }
        return Reply(value: openedNow)
    }
    func pushed(since date: Date) async throws -> [String] { found }
}

@MainActor @Suite struct CommitsMonitorTests {
    private let source = FakeCommits()
    private func monitor(outside: Bool = false) -> CommitsMonitor {
        CommitsMonitor(follows: follows, source: source, outside: outside)
    }
    private func poll(_ m: CommitsMonitor, _ date: Date = now) async { await m.poll(now: date, calendar: calendar) }

    @Test func readsAgainOnlyWhatChanged() async {
        let m = monitor()
        #expect(!m.isReady)
        await poll(m)
        #expect(m.isReady && source.asked == [["aurora/web", "Aurora/api"]] && source.tipReads == 0)
        #expect(m.teammates == ["lia"])
        await poll(m)
        #expect(source.asked.count == 1 && source.tipReads == 1)
        source.tipsNow["Aurora/api"] = "3"
        await poll(m)
        #expect(source.asked.last == ["Aurora/api"] && m.histories["aurora/api"]?.tip == "3")
    }

    @Test func midnightStartsOver() async {
        let m = monitor()
        await poll(m)
        #expect(m.isReady(at: now) && !m.isReady(at: at(1, "00:00")))
        await poll(m, at(1, "00:01"))
        #expect(source.asked.count == 2 && source.asked[1].count == 2)
    }

    @Test func whatCannotBeReadIsNamedInsteadOfCountedAsZero() async {
        let m = monitor()
        source.broken = ["Aurora/api"]
        await poll(m)
        #expect(m.isReady && m.missing == ["api"])
        source.broken = []
        await poll(m)
        #expect(m.missing.isEmpty)

        let none = monitor()
        source.error = .server(502)
        await poll(none)
        #expect(!none.isReady && none.histories.isEmpty)
    }

    @Test func errorKeepsWhatWasReadAndTheLimitPauses() async {
        let m = monitor()
        await poll(m)
        source.error = .rateLimited(until: now.addingTimeInterval(600))
        await poll(m)
        await poll(m, now.addingTimeInterval(60))
        #expect(m.histories.count == 2 && m.isReady && source.tipReads == 1)
        source.error = nil
        await poll(m, now.addingTimeInterval(700))
        #expect(source.tipReads == 2)
    }

    @Test func outsideTheListOnlyWhenAsked() async {
        source.found = ["aurora/WEB", "eu/receitas"]
        source.tipsNow["eu/receitas"] = "9"
        let m = monitor(outside: true)
        await poll(m)
        #expect(source.asked == [["aurora/web", "Aurora/api", "eu/receitas"]])
        m.set(isOn: true, outside: false)
        #expect(m.histories["eu/receitas"] == nil)
        m.set(isOn: false, outside: false)
        await poll(m)
        #expect(source.asked.count == 1 && source.tipReads == 0)
    }

    @Test func whatWasOpenedIsReadOnlyWhenCounted() async {
        var choice = CommitsChoice()
        choice.who = .me
        choice.likeGitHub = true
        source.openedNow = [Commit(id: "p", repo: "aurora/web", who: "eu", date: now, kind: .opened)]
        let m = monitor()
        await poll(m)
        #expect(m.opened == nil && m.isReady(at: now) && !m.isReady(at: now, for: choice))

        // Without them the number would be wrong. The other choices don't depend on them.
        source.openedError = .server(502)
        m.set(isOn: true, outside: false, opened: true)
        await poll(m)
        #expect(m.missesOpened && m.isReady(at: now) && !m.isReady(at: now, for: choice))
        source.openedError = nil
        await poll(m)
        #expect(m.opened?.count == 1 && !m.missesOpened && m.isReady(at: now, for: choice))
        // What was read before stays.
        source.openedError = .rateLimited(until: now.addingTimeInterval(600))
        await poll(m)
        #expect(m.opened?.count == 1 && m.missesOpened)
        m.set(isOn: true, outside: false)
        #expect(m.opened == nil && !m.missesOpened)
    }

    @Test func manyProjectsGoInBatches() async {
        let many = (0..<14).map { Follow("aurora/p\($0)") }
        let m = CommitsMonitor(follows: many, source: source)
        await poll(m)
        #expect(source.asked.map(\.count) == [6, 6, 2])
        m.setFollows(Array(many.prefix(3)))
        #expect(m.histories.count == 3 && m.isReady)
        m.setFollows(many)
        #expect(!m.isReady)
    }
}

@Suite struct GraphQLTests {
    private func read(_ json: String) throws -> GraphAnswer {
        let http = HTTPURLResponse(
            url: URL(string: "https://api.github.com")!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        let reply: Reply<GraphAnswer> = try GitHubClient.read(http, Data(json.utf8))
        return try #require(reply.value)
    }
    private let day = CommitDay.today.interval(now: now, calendar: calendar)

    @Test func namesGoAsVariablesAndDaysDoNotOverlap() {
        let query = CommitsQuery.histories(["aurora/web"], days: [day])
        #expect(query.variables["o0"] == "aurora" && query.variables["n0"] == "web")
        #expect(!query.query.contains("aurora"))
        #expect(query.variables["since0"] == "2026-03-10T03:00:00Z")
        #expect(query.variables["until0"] == "2026-03-11T02:59:59Z")
    }

    @Test func tellsMergesApartAndLeavesOutBots() throws {
        let answer = try read(
            """
            {"data":{"r0":{"defaultBranchRef":{"target":{"oid":"z","people":{"nodes":[{"author":{"name":"L","user":{"login":"lia"}}}]},
            "d0":{"pageInfo":{"hasNextPage":false,"endCursor":null},"nodes":[
            {"oid":"a","authoredDate":"2026-03-10T12:00:00Z","committedDate":"2026-03-10T15:00:00Z","parents":{"totalCount":1},"author":{"name":"L","user":{"login":"lia"}}},
            {"oid":"b","authoredDate":"2026-03-08T12:00:00Z","committedDate":"2026-03-10T15:00:00Z","parents":{"totalCount":1},"author":{"name":"X","user":null}},
            {"oid":"c","authoredDate":"2026-03-10T12:00:00Z","committedDate":"2026-03-10T15:00:00Z","parents":{"totalCount":2},"author":{"name":"L","user":{"login":"lia"}}},
            {"oid":"d","authoredDate":"2026-03-10T12:00:00Z","committedDate":"2026-03-10T15:00:00Z","parents":{"totalCount":1},"author":{"name":"robo[bot]","user":null}}
            ]}}}},"r1":null,"r2":{"defaultBranchRef":null}},"errors":[{"type":"NOT_FOUND"}]}
            """)
        let repos = try answer.repos(["aurora/web", "aurora/sumiu", "aurora/vazio"], rate: nil)
        #expect(repos.map(\.name) == ["aurora/web", "aurora/vazio"] && repos[1].target == nil)
        let commits = try #require(repos[0].target?.days[0]?.nodes).compactMap { $0?.commit(of: "aurora/web", on: day) }
        #expect(commits.map(\.id) == ["a", "b", "c"] && commits.map(\.who) == ["lia", nil, "lia"])
        #expect(commits.map(\.kind) == [.commit, .commit, .merge])
        // Written today counts when it was written; written before, when it arrived.
        #expect(commits.prefix(2).map(\.date) == [at(0, "09:00"), at(0, "12:00")])
    }

    @Test func whatWasOpenedIsSearchedByDay() throws {
        let query = CommitsQuery.opened([0: day, 2: day], after: [2: "abc"])
        #expect(query.variables["q0"] == "author:@me created:2026-03-10T03:00:00Z..2026-03-11T02:59:59Z")
        #expect(query.variables["c0"] == nil && query.variables["c2"] == "abc")
        #expect(query.query.contains("d2: search(type: ISSUE, first: 100, query: $q2, after: $c2)"))

        let json = """
            {"data":{"d0":{"pageInfo":{"hasNextPage":true,"endCursor":"x"},"nodes":[{},
            {"id":"p","createdAt":"2026-03-10T12:00:00Z","repository":{"nameWithOwner":"aurora/web"}}]},"d1":null}}
            """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let pages = try decoder.decode(OpenedAnswer.self, from: Data(json.utf8)).pages(rate: nil)
        #expect(pages.count == 1 && pages[0]?.nodes?.compactMap { $0?.id } == ["p"])
        let limit = OpenedAnswer(data: nil, errors: [GraphAnswer.Problem(type: "RATE_LIMITED")])
        #expect(throws: FetchError.rateLimited(until: now.addingTimeInterval(60))) {
            try limit.pages(rate: nil, now: now)
        }
    }

    @Test func theLimitComesInsideAnAnswerThatLooksFine() throws {
        let answer = try read(#"{"data":null,"errors":[{"type":"RATE_LIMITED"}]}"#)
        #expect(throws: FetchError.rateLimited(until: now.addingTimeInterval(60))) {
            try answer.repos(["a/b"], rate: nil, now: now)
        }
    }
}
