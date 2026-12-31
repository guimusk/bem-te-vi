import Foundation
import Synchronization
import Testing

@testable import BirdCore

private let me: Int32 = 900
private func id(_ pid: Int32) -> MacProcess.ID { .init(pid: pid, start: UInt64(pid) * 10) }

private func process(
    _ pid: Int32, _ path: String, under parent: Int32 = 1, spent: UInt64 = 0, children: UInt64 = 0, memory: UInt64 = 0,
    slowed: Bool = false, mine: Bool = true, work: Work? = nil
) -> MacProcess {
    MacProcess(
        id: id(pid), parent: parent, isMine: mine, path: path, spent: spent, children: children, memory: memory,
        isSlowed: slowed, work: work)
}
private func tests(_ project: String? = "aurora-web") -> Work { Work(kind: .tests, tool: "vitest", project: project) }

private func board(
    _ before: [MacProcess], _ after: [MacProcess], elapsed: Double = 1000, load: Double = 0, hands: Hands = Hands(),
    slowed: Set<MacProcess.ID> = []
) -> MacBoard {
    MacBoard(before: before, after: after, elapsed: elapsed, load: load, hands: hands, slowed: slowed, me: me)
}
private func groups(_ all: [MacProcess]) -> [String: [Int32]] {
    Dictionary(
        uniqueKeysWithValues: Grouping(all, me: me).groups.map { ($0.name, $0.processes.map(\.id.pid).sorted()) })
}

@Suite struct WorkTests {
    @Test func findsTheToolByTheWordsItWasCalledWith() {
        #expect(Work.called(["node", "/w/aurora/node_modules/.bin/vitest", "run"])?.kind == .tests)
        #expect(Work.called(["node (vitest 3)"])?.tool == "vitest")
        #expect(Work.called(["next-server (v16.0.0)"])?.kind == .server)
        #expect(Work.called(["node", "/w/aurora/node_modules/vite/bin/start.js"])?.tool == "vite")
        #expect(Work.called(["go", "test", "./..."])?.kind == .tests)
    }
    @Test func buildingIsNotServing() {
        #expect(Work.called(["node", "/w/node_modules/.bin/next", "build"])?.kind == .build)
        #expect(Work.called(["node", "/w/node_modules/.bin/next", "dev"])?.kind == .server)
    }
    @Test func ignoresWhatIsNotOnTheList() {
        #expect(Work.called(["node", "server.js", "--password=vite-secret"]) == nil)
        #expect(Work.called(["node", "a", "b", "c", "jest"]) == nil)
        #expect(Work.called([]) == nil)
    }

    /// macOS puts the environment right after the words, and it holds passwords.
    @Test func neverReachesTheEnvironment() {
        func block(_ count: UInt8, _ words: [String]) -> [UInt8] {
            [count, 0, 0, 0] + Array("/usr/bin/node".utf8) + [0, 0, 0] + words.flatMap { Array($0.utf8) + [0] }
        }
        let two = block(2, ["node", "vite", "SECRET=jest"])
        #expect(LoadReader.arguments(in: two[...]) == ["node", "vite"])
        #expect(LoadReader.arguments(in: block(0, ["SECRET=1"])[...]) == [])
        #expect(LoadReader.arguments(in: block(9, ["a", "b", "c", "d", "e"])[...]) == ["a", "b", "c", "d"])
        #expect(LoadReader.arguments(in: [1, 0]) == [])
    }
}

@Suite struct GroupingTests {
    private let terminal = "/System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal"

    @Test func anAppIsOneThingWithItsHelpers() {
        let app = "/Applications/Browser.app/Contents"
        let found = groups([
            process(10, "\(app)/MacOS/Browser"),
            process(11, "\(app)/Frameworks/Helper.app/Contents/MacOS/Helper", under: 10),
        ])
        #expect(found == ["Browser": [10, 11]])
    }
    @Test func testsStayWithTheirWorkersAndApartFromWhoStartedThem() {
        let found = groups([
            process(10, terminal), process(11, "login", under: 10, mine: false), process(12, "/bin/zsh", under: 11),
            process(13, "/opt/bin/node", under: 12, work: tests()),
            process(14, "/opt/bin/node", under: 13),
            process(15, "/w/esbuild", under: 13, work: Work(kind: .build, tool: "esbuild")),
        ])
        #expect(found == ["Terminal": [10, 12], "Testes do aurora-web": [13, 14, 15]])
    }
    @Test func theAgentIsApartFromTheTestsItStarted() {
        let found = groups([
            process(10, terminal), process(12, "/bin/zsh", under: 10),
            process(13, "/Users/lia/.local/bin/claude", under: 12), process(14, "/bin/zsh", under: 13),
            process(15, "/opt/bin/node", under: 14, work: tests()),
        ])
        #expect(found == ["Terminal": [10, 12], "Claude Code": [13, 14], "Testes do aurora-web": [15]])
    }
    @Test func whatTheAgentRunsInAShellIsApartFromItsHelpers() {
        let found = groups([
            process(13, "/Users/lia/.local/bin/claude"), process(14, "/bin/zsh", under: 13),
            process(15, "/opt/bin/ffmpeg", under: 14), process(16, "/opt/bin/node", under: 13),
        ])
        #expect(found == ["Claude Code": [13, 14, 16], "ffmpeg": [15]])
    }
    @Test func twoProjectsAreTwoThings() {
        let found = groups([
            process(10, "/opt/bin/node", work: tests()), process(11, "/opt/bin/node", work: tests("aurora-api")),
        ])
        #expect(Set(found.keys) == ["Testes do aurora-web", "Testes do aurora-api"])
    }
    @Test func theSystemHasNoLine() {
        #expect(
            groups([
                process(10, "/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock"),
                process(11, "/usr/libexec/secd"), process(12, "kernel", mine: false),
            ]).isEmpty)
    }
    @Test func aProcessThatIsItsOwnAncestorEndsTheSearch() {
        #expect(groups([process(10, "/opt/a", under: 11), process(11, "/opt/b", under: 10)]).count >= 1)
    }
}

@Suite struct MacBoardTests {
    @Test func countsOnlyTheTimeBetweenTheTwoLooks() {
        let board = board(
            [process(10, "/opt/a", spent: 500)], [process(10, "/opt/a", spent: 700)], load: 50)
        #expect(board.tasks.map(\.load) == [20])
        #expect(board.system == 30)
    }
    @Test func aNewProcessCountsFromItsStart() {
        #expect(board([], [process(10, "/opt/a", spent: 100)]).tasks.first?.load == 10)
    }
    /// A compiler that lived and died between the looks is in the time of its parent.
    @Test func findsTheOnesThatEnded() {
        let make = Work(kind: .build, tool: "make", project: "aurora-api")
        let before = [process(10, "/opt/make", work: make), process(11, "/opt/cc", under: 10, spent: 300)]
        let after = [process(10, "/opt/make", children: 500, work: make)]
        // 300 of the 500 were there before the first look.
        #expect(board(before, after).tasks.first?.load == 20)
    }
    @Test func theSumNeverPassesTheWhole() {
        let board = board([], [process(10, "/opt/a", spent: 5000)], load: 10)
        #expect(board.load == 100)
        #expect(board.system == 0)
    }
    @Test func theSmallOnesGoTogether() {
        let many = (0..<12).map { process(Int32(10 + $0), "/opt/p\($0)", spent: UInt64(20 + $0 * 10)) }
        let lines = board([], many + [process(50, "/opt/small", spent: 1)], load: 90).lines(by: .load)
        #expect(lines.tasks.count == MacBoard.limit)
        #expect(lines.tasks.first?.name == "p11")
        #expect(lines.count == 6)
        #expect(abs(lines.tasks.reduce(lines.load) { $0 + $1.load } - 90.1) < 0.001)
    }
    @Test func byMemoryTheHeavyIdleOneComesFirst() {
        let board = board(
            [], [process(10, "/opt/busy", spent: 500), process(11, "/opt/big", memory: 3 << 30)])
        #expect(board.lines(by: .load).tasks.map(\.name) == ["busy", "big"])
        #expect(board.lines(by: .memory).tasks.map(\.name) == ["big", "busy"])
    }
    @Test func whatWasSlowedStaysAtTheTop() {
        let all = [process(10, "/opt/busy", spent: 500), process(11, "/opt/quiet", slowed: true)]
        let board = board([], all, slowed: [id(11)])
        #expect(board.lines(by: .load).tasks.map(\.name) == ["quiet", "busy"])
        #expect(board.heaviest?.name == "busy")
        // In the background by someone else's order.
        #expect(self.board([], all).tasks.allSatisfy { !$0.isSlowed })
    }
    private func board(_ before: [MacProcess], _ after: [MacProcess]) -> MacBoard {
        MacBoard(before: before, after: after, elapsed: 1000, load: 0, me: me)
    }
    private func board(_ before: [MacProcess], _ after: [MacProcess], load: Double) -> MacBoard {
        MacBoard(before: before, after: after, elapsed: 1000, load: load, me: me)
    }
    private func board(_ before: [MacProcess], _ after: [MacProcess], slowed: Set<MacProcess.ID>) -> MacBoard {
        MacBoard(before: before, after: after, elapsed: 1000, load: 0, slowed: slowed, me: me)
    }
}

@Suite struct KeptTests {
    private func kept(_ path: String, work: Work? = nil, hands: Hands = Hands(), pid: Int32 = 10) -> MacTask.Kept? {
        board([], [process(pid, path, spent: 500, work: work)], hands: hands).tasks.first?.kept
    }
    private func app(_ name: String) -> String { "/Applications/\(name).app/Contents/MacOS/\(name)" }

    @Test func leavesAloneWhatThePersonWorksWith() {
        #expect(kept(app("Ghostty")) == .tool)
        #expect(kept(app("Xcode")) == .tool)
        #expect(kept(app("Claude")) == .tool)
        #expect(kept("/Users/lia/.local/bin/claude") == .agent)
        #expect(kept("/opt/bin/codex") == .agent)
        #expect(kept("/opt/bin/postgres") == .database)
        #expect(kept(app("OrbStack")) == .database)
        #expect(kept("/opt/bin/restic") == .copies)
        #expect(kept(app("Anything"), pid: me) == .itself)
    }
    @Test func leavesAloneTheOneInFrontAndTheOneListening() {
        #expect(kept(app("Browser"), hands: Hands(front: 10)) == .front)
        #expect(kept(app("Browser"), hands: Hands(listening: [10])) == .listening)
        #expect(kept(app("Browser")) == nil)
        #expect(kept("/opt/bin/ffmpeg", hands: Hands(listening: [10])) == .listening)
    }
    @Test func thePagesOfSafariGoWithIt() {
        let page = "/System/Library/Frameworks/WebKit.framework/Versions/A/XPCServices/com.apple.WebKit.WebContent"
        let all = [
            process(10, "/System/Cryptexes/App/System/Applications/Safari.app/Contents/MacOS/Safari", spent: 100),
            process(11, page, spent: 500),
        ]
        func kept(_ hands: Hands) -> MacTask.Kept? {
            board([], all, hands: hands).tasks.first { $0.kind == .web }?.kept
        }
        #expect(kept(Hands(front: 10)) == .front)
        #expect(kept(Hands(front: 99)) == nil)
    }
    @Test func theRestCanBeSlowed() {
        #expect(kept("/opt/bin/node", work: tests()) == nil)
        #expect(kept("/opt/bin/ffmpeg") == nil)
    }
}

@Suite struct SlowListTests {
    @Test func survivesBeingSaved() {
        let list = SlowList([id(3), id(4)])
        #expect(SlowList(saved: list.saved) == list)
        #expect(SlowList(saved: ["", "a:b", "3", "3:4:5"]).ids.isEmpty)
    }
    @Test func includesWhatTheyStarted() {
        let all = [
            process(10, "a", slowed: true), process(11, "b", under: 10, slowed: true),
            process(12, "c", under: 10), process(13, "d", slowed: true),
        ]
        #expect(SlowList([id(10)]).family(in: all) == [id(10), id(11)])
    }
    @Test func theNumberGivenToAnotherIsAnother() {
        let list = SlowList([.init(pid: 10, start: 1)])
        #expect(list.family(in: [process(10, "a", slowed: true)]).isEmpty)
    }
}

/// A Mac where things are slowed only on paper.
private final class Paper: Sendable {
    let slow = Mutex<Set<MacProcess.ID>>([])
    let refuses: Bool
    init(refuses: Bool = false, slow: Set<MacProcess.ID> = []) {
        self.refuses = refuses
        self.slow.withLock { $0 = slow }
    }
    var slower: Slower {
        Slower(
            set: { id, isSlow in
                if self.refuses { return false }
                self.slow.withLock { _ = isSlow ? $0.insert(id).inserted : $0.remove(id) != nil }
                return true
            },
            family: { self.slow.withLock { $0.map { MacProcess(id: $0, parent: 1, path: "", isSlowed: true) } } })
    }
    var now: Set<MacProcess.ID> { slow.withLock { $0 } }
}

@MainActor @Suite struct LoadMonitorTests {
    private func task(_ kept: MacTask.Kept? = nil, slowed: Bool = false) -> MacTask {
        MacTask(
            id: "t", kind: .program, name: "t", detail: "", load: 9, memory: 0, processes: [id(10), id(11)],
            isSlowed: slowed, kept: kept)
    }

    @Test func slowsPutsBackAndSaves() {
        let paper = Paper()
        var saved: [String] = []
        let monitor = LoadMonitor(isOn: true, slowed: [], slower: paper.slower) { saved = $0 }
        monitor.slow(task())
        #expect(paper.now == [id(10), id(11)])
        #expect(saved.count == 2)
        monitor.restore(task(slowed: true))
        #expect(paper.now.isEmpty)
        #expect(saved.isEmpty)
    }
    @Test func neverTouchesTheKept() {
        let paper = Paper()
        LoadMonitor(isOn: true, slowed: [], slower: paper.slower) { _ in }.slow(task(.tool))
        #expect(paper.now.isEmpty)
    }
    @Test func tellsWhenTheMacRefuses() {
        let monitor = LoadMonitor(isOn: true, slowed: [], slower: Paper(refuses: true).slower) { _ in }
        monitor.slow(task())
        #expect(monitor.refused == "t")
    }
    @Test func turningOffPutsEverythingBack() {
        let paper = Paper()
        let monitor = LoadMonitor(isOn: true, slowed: [], slower: paper.slower) { _ in }
        monitor.slow(task())
        monitor.set(false)
        #expect(paper.now.isEmpty)
        #expect(monitor.board == nil)
    }
    /// The app closed without a goodbye the last time, and reading may be off now.
    @Test func putsBackWhatWasLeftBehind() {
        let paper = Paper(slow: [id(10)])
        var saved = ["10:100"]
        LoadMonitor(isOn: false, slowed: saved, slower: paper.slower) { saved = $0 }.start()
        #expect(paper.now.isEmpty)
        #expect(saved.isEmpty)
    }

    /// The real thing, on a process this test starts and ends.
    @Test func slowsARealProcessAndBringsItBack() throws {
        let sleeper = Process()
        sleeper.executableURL = URL(filePath: "/bin/sleep")
        sleeper.arguments = ["30"]
        try sleeper.run()
        defer { sleeper.terminate() }
        func look() -> MacProcess? { LoadReader.family().first { $0.id.pid == sleeper.processIdentifier } }
        let it = try #require(look())
        #expect(!it.isSlowed)
        #expect(!Slower.mac.set(.init(pid: it.id.pid, start: it.id.start + 1), true))
        #expect(Slower.mac.set(it.id, true))
        #expect(look()?.isSlowed == true)
        Slower.mac.restore(SlowList([it.id]))
        #expect(look()?.isSlowed == false)
    }
    @Test func neverSlowsItself() {
        let mine = LoadReader.family().first { $0.id.pid == getpid() }
        #expect(mine.map { Slower.mac.set($0.id, true) } == false)
    }
}

@Suite struct LoadWordsTests {
    @Test func says() {
        #expect(Words.load(0) == "0%")
        #expect(Words.load(0.2) == "menos de 1%")
        #expect(Words.load(33.6) == "34%")
        #expect(Words.memory(640 << 20) == "640 MB")
        #expect(Words.memory(2_254_857_830) == "2,1 GB")
    }
    @Test func heatThatMatters() {
        #expect(!Heat(.fair).matters)
        #expect(Heat(.serious).matters && Heat(.critical).matters)
    }
}
