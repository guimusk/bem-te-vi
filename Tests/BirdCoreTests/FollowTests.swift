import Foundation
import Testing

@testable import BirdCore

private func choices(_ levels: [Topic: Level], repo: String = repo) -> Follow {
    var follow = Follow(repo)
    for (topic, level) in levels { follow[topic] = level }
    return follow
}

@Suite struct FollowTests {
    @Test func startsWithEverythingOn() {
        #expect(Topic.allCases.allSatisfy { Follow(repo).notifies($0) })
    }

    @Test func survivesSavingAndReading() {
        let all = [Follow("a/a"), choices([.commits: .hidden, .runs: .shown])]
        #expect(FollowList.read(saved: FollowList.data(all), names: ["outro/nome"]) == all)
    }

    @Test func takesTheListOfAnEarlierVersion() {
        #expect(FollowList.read(saved: nil, names: ["a/a", "b/b"]) == [Follow("a/a"), Follow("b/b")])
        #expect(FollowList.read(saved: Data("quebrado".utf8), names: ["a/a"]) == [Follow("a/a")])
        #expect(FollowList.read(saved: nil, names: nil).isEmpty)
    }

    @Test func somethingFromANewerVersionDoesNotLoseTheList() {
        let json = #"[{"repo":"a/a","levels":{"releases":"notified","merges":"loud","commits":"shown"}}]"#
        let read = FollowList.read(saved: Data(json.utf8), names: nil)
        #expect(read == [choices([.commits: .shown], repo: "a/a")])
    }

    @Test func goingBackToTheDefaultIsTheDefault() {
        var follow = choices([.merges: .hidden])
        follow[.merges] = .notified
        #expect(follow == Follow(repo))
        #expect(choices([.runs: .hidden]).copy(to: "a/a") == choices([.runs: .hidden], repo: "a/a"))
    }
}

/// What the person asked for from each project decides what is read, listed and announced.
@MainActor @Suite struct ChoicesTests {
    let source = FakeTeam()
    final class Box { var news: [[TeamEvent]] = [] }
    func monitor(_ follow: Follow) -> (TeamMonitor, Box) {
        let m = TeamMonitor(follows: [follow], source: source)
        let box = Box()
        m.onNews = { box.news.append($0) }
        return (m, box)
    }

    @Test func onlySeenIsListedInSilence() async {
        let (m, box) = monitor(choices([.commits: .shown]))
        await m.poll()
        source.page = .success([event("a1", "lia", .push), event("a2", "teo", .merge, branch: "x")])
        await m.poll()
        #expect(Set(m.events.map(\.id)) == ["a1", "a2"])
        #expect(box.news.map { $0.map(\.id) } == [["a2"]])
    }

    @Test func hiddenIsNeitherListedNorAnnounced() async {
        let (m, box) = monitor(choices([.merges: .hidden]))
        await m.poll()
        source.page = .success([event("a1", "lia", .merge)])
        await m.poll()
        #expect(m.events.isEmpty && box.news.isEmpty)
    }

    @Test func whatNobodyWantsIsNotRead() async {
        let (m, _) = monitor(choices([.pulls: .hidden]))
        await m.poll()
        #expect(source.reads == 1 && source.pullReads == 0)
        m.setFollows([choices([.commits: .hidden, .merges: .hidden])])
        await m.poll()
        #expect(source.reads == 1 && source.pullReads == 1)
        m.setFollows([choices([.commits: .hidden, .merges: .hidden, .pulls: .hidden])])
        await m.poll()
        #expect(source.reads == 1 && source.pullReads == 1)
    }

    @Test func turningATopicOnFillsTheListWithoutAnnouncingThePast() async {
        source.pullPage = [event("p1", "lia", .pullRequest, title: "Tela nova")]
        let (m, box) = monitor(choices([.pulls: .hidden, .merges: .hidden]))
        source.page = .success([event("a1", "teo", .merge)])
        await m.poll()
        #expect(m.events.isEmpty)
        m.setFollows([Follow(repo)])
        await m.poll()
        #expect(Set(m.events.map(\.id)) == ["p1", "a1"] && box.news.isEmpty)
        // The whole page is asked for again: "nothing changed" would leave the list empty.
        #expect(source.etags == [nil, nil])
        m.setFollows([choices([.merges: .hidden])])
        #expect(m.events.map(\.id) == ["p1"])
    }

    @Test func changingOnlyTheNotificationDoesNotReadEverythingAgain() async {
        let (m, _) = monitor(Follow(repo))
        await m.poll()
        m.setFollows([choices([.commits: .shown])])
        await m.poll()
        #expect(source.etags == [nil, "v1"])
    }

    @Test func changingTheMindDuringTheReadIsRespected() async {
        let (m, box) = monitor(Follow(repo))
        await m.poll()
        source.page = .success([event("a1")])
        source.during = { m.setFollows([choices([.commits: .shown])]) }
        await m.poll()
        #expect(box.news.isEmpty && m.events.count == 1)
        source.page = .success([event("a2")])
        source.during = { m.setFollows([choices([.commits: .hidden, .merges: .hidden])]) }
        await m.poll()
        #expect(box.news.isEmpty && m.events.isEmpty)
    }

    /// Without the runs, nobody else would tell that the project can't be read.
    @Test func tellsWhenAProjectWithoutRunsCannotBeRead() async {
        let (m, _) = monitor(choices([.runs: .hidden]))
        source.page = .failure(.notFound)
        await m.poll()
        #expect(m.notice?.blind == true)
        source.page = .success([])
        await m.poll()
        #expect(m.notice == nil)
        source.pullError = .unreachable
        await m.poll()
        #expect(m.notice == nil)  // a single failure is no cause for alarm
        await m.poll()
        #expect(m.notice != nil)
        m.setFollows([Follow(repo)])
        #expect(m.notice == nil)  // now it is up to the runs' monitor
    }

    @Test func theLoginProblemIsTold() async {
        let (m, _) = monitor(choices([.runs: .hidden]))
        source.login = .failure(.ghLoggedOut)
        await m.poll()
        #expect(m.notice?.title == "O gh está sem login")
        m.setOnline(false)
        #expect(m.notice?.title == "Sem internet")
    }

    @Test func aProjectNotReachedBeforeThePauseIsNotTakenAsRead() async {
        let m = TeamMonitor(follows: [Follow("a/a"), choices([.runs: .hidden])], source: source)
        source.page = .failure(.rateLimited(until: .now.addingTimeInterval(900)))
        await m.poll()
        #expect(m.lastRead == nil && m.notice?.title == "Limite de consultas do GitHub no fim")
    }
}

private final class FakeCatalog: CatalogSource, @unchecked Sendable {
    var pages: [Result<[Project], FetchError>] = []
    var asked: [Int] = []
    func projects(page: Int) async throws -> Reply<[Project]> {
        asked.append(page)
        return Reply(value: page <= pages.count ? try pages[page - 1].get() : [])
    }
    func project(_ name: String) async throws -> Project { throw FetchError.notFound }
}

@MainActor @Suite struct CatalogTests {
    private let source = FakeCatalog()
    private func full(_ prefix: String) -> [Project] {
        (0..<Catalog.pageSize).map { Project(name: "\(prefix)/p\($0)") }
    }

    @Test func readsEveryPageOnceAndLeavesOutTheArchived() async {
        let last = [Project(name: "b/novo"), Project(name: "A/p0"), Project(name: "b/velho", isArchived: true)]
        source.pages = [.success(full("a")), .success(last)]
        let catalog = Catalog(source: source)
        await catalog.load()
        #expect(source.asked == [1, 2] && catalog.projects.count == 101 && !catalog.truncated)
        #expect(catalog.owners == ["a", "b"])
    }

    @Test func asksAgainOnlyWhenOldOrForced() async {
        source.pages = [.success([Project(name: "a/a")])]
        let catalog = Catalog(source: source)
        await catalog.load(now: t0)
        await catalog.load(now: t0.addingTimeInterval(60))
        #expect(source.asked == [1])
        await catalog.load(force: true, now: t0.addingTimeInterval(60))
        await catalog.load(now: t0.addingTimeInterval(1000))
        #expect(source.asked == [1, 1, 1])
    }

    @Test func anErrorKeepsTheListAndTriesAgainNextTime() async {
        source.pages = [.success([Project(name: "a/a")])]
        let catalog = Catalog(source: source)
        await catalog.load(now: t0)
        source.pages = [.failure(.offline)]
        await catalog.load(force: true, now: t0)
        #expect(catalog.projects.count == 1 && catalog.error == .offline && !catalog.loading)
        source.pages = [.success([])]
        await catalog.load(force: true, now: t0)
        #expect(catalog.projects.isEmpty && catalog.error == nil)
    }

    @Test func aHugeAccountStopsSomewhereAndSaysSo() async {
        source.pages = (0..<20).map { .success(full("d\($0)")) }
        let catalog = Catalog(source: source)
        await catalog.load()
        #expect(source.asked.count == Catalog.lastPage && catalog.truncated)
    }

    @Test func search() {
        let all = ["aurora/web", "aurora/api", "farol/Web-Antiga"].map { Project(name: $0) }
        func names(_ text: String, _ owner: String? = nil) -> [String] {
            Catalog.search(all, text: text, owner: owner).map(\.name)
        }
        #expect(names("").count == 3)
        #expect(names("WEB") == ["aurora/web", "farol/Web-Antiga"])
        #expect(names("web auro") == ["aurora/web"])
        #expect(names("web", "farol") == ["farol/Web-Antiga"])
        #expect(names("https://github.com/aurora/api/pulls") == ["aurora/api"])
        #expect(names("nada disso").isEmpty)
    }

    @Test func readsGitHubsAnswer() throws {
        let json = """
            [{"full_name":"dono/exemplo","private":true,"archived":false,"pushed_at":"2026-12-28T20:29:45Z","fork":false},
            {"full_name":"dono/vazio","private":false,"archived":true,"pushed_at":null}]
            """
        let answer = HTTPURLResponse(
            url: URL(string: "https://api.github.com")!, statusCode: 200, httpVersion: nil, headerFields: [:])!
        let reply: Reply<[Project]> = try GitHubClient.read(answer, Data(json.utf8))
        let rows = try #require(reply.value)
        #expect(rows[0].isPrivate && rows[0].owner == "dono" && rows[0].short == "exemplo" && rows[0].pushedAt != nil)
        #expect(rows[1].isArchived && rows[1].pushedAt == nil)
    }
}
