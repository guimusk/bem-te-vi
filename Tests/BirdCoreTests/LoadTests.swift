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

private func weigh(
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
        let board = weigh(
            [process(10, "/opt/a", spent: 500)], [process(10, "/opt/a", spent: 700)], load: 50)
        #expect(board.tasks.map(\.load) == [20])
        #expect(board.system == 30)
    }
    @Test func aNewProcessCountsFromItsStart() {
        #expect(weigh([], [process(10, "/opt/a", spent: 100)]).tasks.first?.load == 10)
    }
    /// A compiler that lived and died between the looks is in the time of its parent.
    @Test func findsTheOnesThatEnded() {
        let make = Work(kind: .build, tool: "make", project: "aurora-api")
        let before = [process(10, "/opt/make", work: make), process(11, "/opt/cc", under: 10, spent: 300)]
        let after = [process(10, "/opt/make", children: 500, work: make)]
        // 300 of the 500 were there before the first look.
        #expect(weigh(before, after).tasks.first?.load == 20)
    }
    @Test func theSumNeverPassesTheWhole() {
        let board = weigh([], [process(10, "/opt/a", spent: 5000)], load: 10)
        #expect(board.load == 100)
        #expect(board.system == 0)
    }
    @Test func theSmallOnesGoTogether() {
        var all = [process(50, "/opt/small", spent: 1)]
        for i in 0..<12 { all.append(process(Int32(10 + i), "/opt/p\(i)", spent: UInt64(20 + i * 10))) }
        let lines = weigh([], all, load: 90).lines(by: .load)
        #expect(lines.tasks.count == MacBoard.limit)
        #expect(lines.tasks.first?.name == "p11")
        #expect(lines.count == 6)
        let whole: Double = lines.tasks.map(\.load).reduce(lines.load, +)
        #expect(abs(whole - 90.1) < 0.001)
    }
    @Test func byMemoryTheHeavyIdleOneComesFirst() {
        let board = weigh(
            [], [process(10, "/opt/busy", spent: 500), process(11, "/opt/big", memory: 3 << 30)])
        #expect(board.lines(by: .load).tasks.map(\.name) == ["busy", "big"])
        #expect(board.lines(by: .memory).tasks.map(\.name) == ["big", "busy"])
    }
    @Test func whatWasSlowedStaysAtTheTop() {
        let all = [process(10, "/opt/busy", spent: 500), process(11, "/opt/quiet", slowed: true)]
        let board = weigh([], all, slowed: [id(11)])
        #expect(board.lines(by: .load).tasks.map(\.name) == ["quiet", "busy"])
        #expect(board.heaviest?.name == "busy")
        // In the background by someone else's order.
        #expect(weigh([], all).tasks.allSatisfy { !$0.isSlowed })
    }
}

@Suite struct KeptTests {
    private func kept(_ path: String, work: Work? = nil, hands: Hands = Hands(), pid: Int32 = 10) -> MacTask.Kept? {
        weigh([], [process(pid, path, spent: 500, work: work)], hands: hands).tasks.first?.kept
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
            weigh([], all, hands: hands).tasks.first { $0.kind == .web }?.kept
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
            hold: slowed ? .slowed : nil, kept: kept)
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

/// A Mac where things are paused only on paper, with one terminal tab waiting for process 10.
private final class PausePaper: Sendable {
    let log = Mutex<[String]>([])
    let refused: Set<Int32>
    init(refused: Set<Int32> = []) { self.refused = refused }
    var pauser: Pauser {
        Pauser(
            set: { it, pause in
                if self.refused.contains(it.pid) { return false }
                self.log.withLock { $0.append("\(pause ? "stop" : "go") \(it.pid)") }
                return true
            },
            shell: { $0 == id(10) ? id(5) : nil })
    }
    func take() -> [String] {
        log.withLock { log in
            defer { log = [] }
            return log
        }
    }
}

@Suite struct PauseTests {
    private func list(_ pids: Int32..., shell: Int32? = nil) -> PauseList {
        var list = PauseList()
        for pid in pids { list.add(id(pid), shell: shell.map(id)) }
        return list
    }

    @Test func survivesBeingSaved() {
        var both = list(3, shell: 2)
        both.add(id(4), shell: nil)
        #expect(both.saved == ["3:30:2:20", "4:40"])
        #expect(PauseList(saved: both.saved) == both)
        #expect(PauseList(saved: ["", "3", "3:4:5", "3:4:5:x"]).ids.isEmpty)
    }
    /// Whoever starts the others stops first, and the terminal's shell before everyone. The way back is the opposite.
    @Test func stopsAndGoesOnInOrder() {
        let paper = PausePaper()
        var it = list(12, 10, 11, shell: 5)
        #expect(paper.pauser.pause(it) == [id(10), id(11), id(12)])
        #expect(paper.take() == ["stop 5", "stop 10", "stop 11", "stop 12"])
        paper.pauser.resume(it.ids, of: &it)
        #expect(paper.take() == ["go 12", "go 11", "go 10", "go 5"])
        #expect(it == PauseList())
    }
    @Test func theShellWaitsForTheLastOne() {
        let paper = PausePaper()
        var it = list(10, 11, shell: 5)
        paper.pauser.resume([id(10)], of: &it)
        #expect(paper.take() == ["go 10"])
        paper.pauser.resume([id(11)], of: &it)
        #expect(paper.take() == ["go 11", "go 5"])
    }

    @Test func onlyWhatADeveloperRunsCanBePaused() {
        func task(_ path: String, under parent: Int32 = 50, work: Work? = nil) -> MacTask? {
            let all = [
                process(40, "/System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal"),
                process(50, "/bin/zsh", under: 40), process(60, path, under: parent, memory: 1 << 30, work: work),
            ]
            return weigh([], all).tasks.first { $0.processes.contains(id(60)) }
        }
        #expect(task("/opt/bin/node", work: tests())?.canPause == true)
        #expect(task("/opt/bin/ffmpeg")?.canPause == true)
        #expect(task("/opt/bin/hotkeys", under: 1)?.canPause == false)
        #expect(task("/opt/bin/rsync")?.canPause == false)
        #expect(task("/opt/bin/postgres")?.canPause == false)
        #expect(task("/Applications/Music Box.app/Contents/MacOS/Box", under: 1)?.canPause == false)
    }

    /// The same tests started again while the first ones are paused: nobody asked to pause those.
    @Test func startedAgainIsAnotherLine() throws {
        let all = [
            process(10, "/opt/bin/node", memory: 1 << 30, work: tests()),
            process(11, "/opt/bin/node", under: 10, memory: 1 << 30, work: tests()),
            process(20, "/opt/bin/node", memory: 1 << 30, work: tests()),
        ]
        let board = MacBoard(before: [], after: all, elapsed: 1000, load: 0, paused: [id(10)], me: me)
        #expect(board.tasks.count == 2)
        let paused = try #require(board.tasks.first { $0.isPaused })
        #expect(paused.processes == [id(10), id(11)])
        #expect(board.tasks.first { !$0.isPaused }?.processes == [id(20)])
        #expect(board.lines(by: .load).tasks.first == paused)
    }
}

@MainActor @Suite struct PausingTests {
    private func task(canPause: Bool = true, kept: MacTask.Kept? = nil) -> MacTask {
        MacTask(
            id: "t", kind: .work(.tests), name: "t", detail: "", load: 9, memory: 0, processes: [id(10), id(11)],
            kept: kept, canPause: canPause)
    }

    @Test func pausesGoesOnAndSaves() {
        let paper = PausePaper()
        var saved: [String] = []
        let monitor = LoadMonitor(
            isOn: true, slower: Paper().slower, pauser: paper.pauser, savePaused: { saved = $0 })
        monitor.pause(task())
        #expect(paper.take() == ["stop 5", "stop 10", "stop 11"])
        #expect(saved == ["10:100:5:50", "11:110"])
        monitor.restore(task())
        #expect(paper.take() == ["go 11", "go 10", "go 5"])
        #expect(saved.isEmpty)
    }
    @Test func neverPausesTheOthers() {
        let paper = PausePaper()
        let monitor = LoadMonitor(isOn: true, slower: Paper().slower, pauser: paper.pauser)
        monitor.pause(task(canPause: false))
        monitor.pause(task(kept: .front))
        #expect(paper.take().isEmpty)
    }
    @Test func aRefusalLetsTheTerminalGo() {
        let paper = PausePaper(refused: [10, 11])
        var saved = ["x"]
        let monitor = LoadMonitor(
            isOn: true, slower: Paper().slower, pauser: paper.pauser, savePaused: { saved = $0 })
        monitor.pause(task())
        #expect(monitor.refused == "t")
        #expect(paper.take() == ["stop 5", "go 5"])
        #expect(saved.isEmpty)
    }
    @Test func whatWasSlowComesBackAtItsPace() {
        let slow = Paper()
        let monitor = LoadMonitor(isOn: true, slower: slow.slower, pauser: PausePaper().pauser)
        monitor.slow(task())
        monitor.pause(task())
        #expect(slow.now.isEmpty)
    }
    @Test func turningOffLetsEverythingGo() {
        let paper = PausePaper()
        let monitor = LoadMonitor(isOn: true, slower: Paper().slower, pauser: paper.pauser)
        monitor.pause(task())
        _ = paper.take()
        monitor.set(false)
        #expect(paper.take() == ["go 11", "go 10", "go 5"])
    }
    /// The app closed without a goodbye the last time.
    @Test func letsGoWhatWasLeftBehind() {
        let paper = PausePaper()
        var saved = ["10:100:5:50"]
        LoadMonitor(
            isOn: false, paused: saved, slower: Paper().slower, pauser: paper.pauser, savePaused: { saved = $0 }
        ).start()
        #expect(paper.take() == ["go 10", "go 5"])
        #expect(saved.isEmpty)
    }

    private func find(_ pid: Int32) -> MacProcess? { LoadReader.family().first { $0.id.pid == pid } }

    /// The real thing, on a process this test starts and ends.
    @Test func pausesARealProcess() throws {
        let sleeper = Process()
        sleeper.executableURL = URL(filePath: "/bin/sleep")
        sleeper.arguments = ["30"]
        try sleeper.run()
        defer { kill(sleeper.processIdentifier, SIGKILL) }
        let it = try #require(find(sleeper.processIdentifier))
        #expect(!it.isPaused)
        #expect(!Pauser.mac.set(.init(pid: it.id.pid, start: it.id.start + 1), true))
        #expect(Pauser.mac.shell(it.id) == nil)
        #expect(Pauser.mac.set(it.id, true))
        #expect(find(it.id.pid)?.isPaused == true)
        #expect(Pauser.mac.set(it.id, false))
        #expect(find(it.id.pid)?.isPaused == false)
    }
    /// In a terminal, the shell must not see its task stop: it would take the terminal back, and Ctrl-C would no longer
    /// reach the task.
    @Test func theTerminalStaysWithTheTask() async throws {
        let terminal = Process()
        let keyboard = Pipe()
        terminal.executableURL = URL(filePath: "/usr/bin/script")
        terminal.arguments = ["-q", "/dev/null", "/bin/bash", "--norc", "--noprofile", "-i"]
        terminal.standardInput = keyboard
        terminal.standardOutput = FileHandle.nullDevice
        try terminal.run()
        var ends = [terminal.processIdentifier]
        defer { for pid in ends { kill(pid, SIGKILL) } }
        func child(of pid: Int32) async throws -> MacProcess {
            for _ in 0..<100 {
                if let it = LoadReader.family().first(where: { $0.parent == pid }) { return it }
                try await Task.sleep(for: .milliseconds(50))
            }
            throw CancellationError()
        }
        let shell = try await child(of: terminal.processIdentifier)
        ends.append(shell.id.pid)
        keyboard.fileHandleForWriting.write(Data("/bin/sleep 30\n".utf8))
        let task = try await child(of: shell.id.pid)
        ends.append(task.id.pid)
        // Started a moment before it has the terminal.
        for _ in 0..<100 where Pauser.mac.shell(task.id) == nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(Pauser.mac.shell(task.id) == shell.id)

        var list = PauseList()
        list.add(task.id, shell: Pauser.mac.shell(task.id))
        #expect(Pauser.mac.pause(list) == [task.id])
        #expect(find(task.id.pid)?.isPaused == true && find(shell.id.pid)?.isPaused == true)
        try await Task.sleep(for: .milliseconds(300))
        Pauser.mac.resume([task.id], of: &list)
        try await Task.sleep(for: .milliseconds(300))
        #expect(find(task.id.pid)?.isPaused == false && find(shell.id.pid)?.isPaused == false)
        // Still in front, with the shell waiting for it.
        #expect(Pauser.mac.shell(task.id) == shell.id)
    }
    @Test func neverPausesItself() {
        let mine = find(getpid())
        #expect(mine.map { Pauser.mac.set($0.id, true) } == false)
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
