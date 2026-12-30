import Foundation
import Testing

@testable import BirdCore

private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
    return calendar
}()
/// 14h in São Paulo.
private let now = try! Date("2026-12-30T17:00:00Z", strategy: .iso8601)

/// A folder of its own for each test, gone when it ends.
private final class Disk {
    let root: String
    init() {
        root = NSTemporaryDirectory() + "usage-\(UUID().uuidString)"
        try! FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
        // The temporary folder is behind a link, and the reader answers with the real path.
        realRoot = realpath(root, nil).map { String(cString: $0) } ?? root
    }
    let realRoot: String
    deinit { try? FileManager.default.removeItem(atPath: root) }

    func add(_ name: String, _ text: String) {
        let path = "\(root)/\(name)"
        let folder = (path as NSString).deletingLastPathComponent
        try! FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        if let file = FileHandle(forWritingAtPath: path) {
            file.seekToEndOfFile()
            file.write(Data(text.utf8))
            try! file.close()
        } else {
            try! Data(text.utf8).write(to: URL(filePath: path))
        }
        touch(name, now)
    }
    func touch(_ name: String, _ date: Date) {
        try! FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: "\(root)/\(name)")
    }
    func born(_ name: String, _ date: Date) {
        try! FileManager.default.setAttributes([.creationDate: date], ofItemAtPath: "\(root)/\(name)")
    }
    var folders: UsageFolders { UsageFolders([.claude: ["\(root)/claude"], .codex: ["\(root)/codex"]]) }
    func reader() -> UsageReader { UsageReader(folders: folders, names: PlaceNames(home: root)) }
}

private func claude(
    _ id: String, _ time: String = "2026-12-30T15:00:00.000Z", input: Int = 0, write: Int = 0, read: Int = 0,
    output: Int = 0, cwd: String = "/tmp/aurora-web", type: String = "assistant"
) -> String {
    #"{"parentUuid":null,"cwd":"\#(cwd)","message":{"content":[{"type":"text","text":"segredo"}],"id":"\#(id)","model":"m","usage":{"input_tokens":\#(input),"cache_creation_input_tokens":\#(write),"cache_read_input_tokens":\#(read),"output_tokens":\#(output)}},"type":"\#(type)","timestamp":"\#(time)"}"#
        + "\n"
}

private func codex(_ type: String, _ payload: String, _ time: String = "2026-12-30T15:00:00.000Z") -> String {
    #"{"timestamp":"\#(time)","type":"\#(type)","payload":\#(payload)}"# + "\n"
}
private func count(
    total: (Int, Int, Int), last: (Int, Int, Int), _ time: String = "2026-12-30T15:00:00.000Z"
) -> String {
    func usage(_ n: (Int, Int, Int)) -> String {
        #"{"input_tokens":\#(n.0),"cached_input_tokens":\#(n.1),"output_tokens":\#(n.2),"reasoning_output_tokens":0,"total_tokens":\#(n.0 + n.2)}"#
    }
    return codex(
        "event_msg",
        #"{"type":"token_count","info":{"total_token_usage":\#(usage(total)),"last_token_usage":\#(usage(last)),"model_context_window":200000},"rate_limits":null}"#,
        time)
}

@Suite struct UsageReaderTests {
    @Test func countsEachAnswerOnce() async {
        let disk = Disk()
        // The same answer in three lines, and once more in another file.
        let line = claude("a", input: 2, write: 100, read: 900, output: 30)
        disk.add("claude/p/one.jsonl", line + line + line + claude("b", input: 1, output: 5))
        disk.add("claude/p/one/subagents/two.jsonl", line + claude("c", output: 7))
        let entries = await disk.reader().read([.claude], now: now, calendar: calendar)
        #expect(entries.count == 3)
        let board = UsageBoard(entries: entries, tools: [.claude], calendar: calendar)
        #expect(board.total == Tokens(input: 103, output: 42, reread: 900))
        #expect(board.total.new == 145)
        #expect(board.places == [.init(name: "aurora-web", new: 145)])
        // 15h in UTC is noon there.
        #expect(board.hours[.claude]?[12] == 145)
    }

    @Test func keepsTheLargestCountOfAnAnswer() async {
        let disk = Disk()
        disk.add("claude/p/a.jsonl", claude("a", input: 5, output: 1) + claude("a", input: 5, output: 80))
        let entries = await disk.reader().read([.claude], now: now, calendar: calendar)
        #expect(entries.map(\.tokens) == [Tokens(input: 5, output: 80)])
    }

    @Test func leavesOutOtherDaysAndOtherLines() async {
        let disk = Disk()
        disk.add(
            "claude/p/a.jsonl",
            claude("old", "2026-12-30T02:59:59.999Z", output: 1)
                + claude("today", "2026-12-30T03:00:00.000Z", output: 2)
                + claude("next", "2026-12-31T03:00:00.000Z", output: 4) + claude("asked", output: 8, type: "user")
                // What a tool answered, with a usage inside.
                + #"{"type":"user","timestamp":"2026-12-30T15:00:00.000Z","toolUseResult":{"usage":{"input_tokens":900}}}"#
                + "\n" + "{broken \"usage\":{\n" + "\n")
        disk.add("claude/p/yesterday.jsonl", claude("x", output: 16))
        disk.touch("claude/p/yesterday.jsonl", now.addingTimeInterval(-86400))
        let entries = await disk.reader().read([.claude], now: now, calendar: calendar)
        #expect(entries.map(\.tokens.output) == [2])
    }

    @Test func readsOnlyWhatWasAdded() async {
        let disk = Disk()
        let reader = disk.reader()
        let path = "\(disk.realRoot)/claude/p/a.jsonl"
        disk.add("claude/p/a.jsonl", claude("a", output: 1))
        _ = await reader.read([.claude], now: now, calendar: calendar)
        let first = await reader.bytes
        let more = claude("b", output: 2)
        // Half a line: it is still being written.
        disk.add("claude/p/a.jsonl", String(more.prefix(120)))
        #expect(await reader.read([.claude], changed: [path], now: now, calendar: calendar).count == 1)
        disk.add("claude/p/a.jsonl", String(more.dropFirst(120)))
        #expect(await reader.read([.claude], changed: [path], now: now, calendar: calendar).count == 2)
        #expect(await reader.bytes == first + 120 + more.utf8.count)
        // Nothing new, nothing read.
        _ = await reader.read([.claude], now: now, calendar: calendar)
        #expect(await reader.bytes == first + 120 + more.utf8.count)
    }

    @Test func ignoresChangesOutsideItsFolders() async {
        let disk = Disk()
        disk.add("other/a.jsonl", claude("a", output: 1))
        disk.add("claude/p/notes.txt", claude("b", output: 1))
        let changed = ["\(disk.realRoot)/other/a.jsonl", "\(disk.realRoot)/claude/p/notes.txt"]
        let reader = disk.reader()
        _ = await reader.read([.claude], now: now, calendar: calendar)
        #expect(await reader.read([.claude], changed: changed, now: now, calendar: calendar).isEmpty)
    }

    @Test func startsOverWhenTheFileIsReplaced() async {
        let disk = Disk()
        let reader = disk.reader()
        disk.add("claude/p/a.jsonl", claude("a", output: 1) + claude("b", output: 1))
        _ = await reader.read([.claude], now: now, calendar: calendar)
        try? FileManager.default.removeItem(atPath: "\(disk.root)/claude/p/a.jsonl")
        disk.add("claude/p/a.jsonl", claude("c", output: 1))
        #expect(await reader.read([.claude], now: now, calendar: calendar).count == 3)
    }

    @Test func findsWhereTodayStartsInAnOldFile() async {
        let disk = Disk()
        let reader = disk.reader()
        let padding = String(repeating: "x", count: 4000)
        func day(_ date: String, _ prefix: String) -> String {
            (0..<1500).map { n in
                #"{"type":"user","text":"\#(padding)","timestamp":"\#(date)T1\#(n / 150):00:00.000Z"}"# + "\n"
                    + claude("\(prefix)\(n)", "\(date)T1\(n / 150):00:00.000Z", output: 1)
            }.joined()
        }
        disk.add("claude/p/a.jsonl", day("2026-12-28", "a") + day("2026-12-29", "b") + day("2026-12-30", "c"))
        disk.born("claude/p/a.jsonl", now.addingTimeInterval(-3 * 86400))
        #expect(await reader.read([.claude], now: now, calendar: calendar).count == 1500)
        // A third of the file, and at most a piece more.
        #expect(await reader.bytes < 1500 * 4600 + 2 << 20)
    }

    @Test func readsALineLongerThanAPiece() async {
        let disk = Disk()
        let long = #"{"type":"user","text":"\#(String(repeating: "x", count: 5 << 20))"}"# + "\n"
        disk.add("claude/p/a.jsonl", claude("a", output: 1) + long + claude("b", output: 1))
        #expect(await disk.reader().read([.claude], now: now, calendar: calendar).count == 2)
    }

    @Test func forgetsTheDayBefore() async {
        let disk = Disk()
        let reader = disk.reader()
        disk.add("claude/p/a.jsonl", claude("a", output: 1))
        #expect(await reader.read([.claude], now: now, calendar: calendar).count == 1)
        let tomorrow = now.addingTimeInterval(86400)
        #expect(await reader.read([.claude], changed: [], now: tomorrow, calendar: calendar).isEmpty)
    }

    @Test func forgetsWhatWasTurnedOff() async {
        let disk = Disk()
        let reader = disk.reader()
        disk.add("claude/p/a.jsonl", claude("a", output: 1))
        disk.add("codex/2026/12/30/rollout-a.jsonl", count(total: (10, 0, 1), last: (10, 0, 1)))
        #expect(await reader.read([.claude, .codex], now: now, calendar: calendar).count == 2)
        #expect(await reader.read([.codex], now: now, calendar: calendar).map(\.tool) == [.codex])
        #expect(await reader.read([], now: now, calendar: calendar).isEmpty)
        #expect(await reader.read([.claude], now: now, calendar: calendar).count == 1)
    }

    @Test func countsCodex() async {
        let disk = Disk()
        let first = count(total: (1000, 600, 50), last: (1000, 600, 50))
        disk.add(
            "codex/2026/12/30/rollout-a.jsonl",
            codex("session_meta", #"{"id":"s","cwd":"/tmp/aurora-api"}"#)
                // Before the first answer there is no count.
                + codex("event_msg", #"{"type":"token_count","info":null,"rate_limits":{}}"#) + first
                // Only the limits changed: the count comes again.
                + first + codex("turn_context", #"{"cwd":"/tmp/aurora-docs","model":"m"}"#)
                + count(total: (2500, 1800, 90), last: (1500, 1200, 40)))
        let entries = await disk.reader().read([.codex], now: now, calendar: calendar)
        let board = UsageBoard(entries: entries, tools: [.codex], calendar: calendar)
        // The cached part is inside the input.
        #expect(board.total == Tokens(input: 700, output: 90, reread: 1800))
        #expect(board.places == [.init(name: "aurora-api", new: 450), .init(name: "aurora-docs", new: 340)])
    }

    @Test func leavesOutThePastOfAForkedCodexSession() async {
        let disk = Disk()
        disk.add(
            "codex/2026/12/30/rollout-b.jsonl",
            codex("session_meta", #"{"id":"s","cwd":"/tmp/a","forked_from_id":"p"}"#, "2026-12-30T15:00:00.000Z")
                + count(total: (1000, 0, 50), last: (1000, 0, 50), "2026-12-30T15:00:00.010Z")
                + count(total: (1300, 0, 60), last: (300, 0, 10), "2026-12-30T15:00:09.000Z"))
        #expect(await disk.reader().read([.codex], now: now, calendar: calendar).map(\.tokens.new) == [310])
    }

    /// Codex moves the file to another folder when a session is archived.
    @Test func countsAnArchivedCodexSessionOnce() async throws {
        let disk = Disk()
        let folders = UsageFolders([.codex: ["\(disk.root)/codex", "\(disk.root)/archived"]])
        let reader = UsageReader(folders: folders, names: PlaceNames(home: disk.root))
        disk.add("codex/2026/12/30/rollout-c.jsonl", count(total: (1000, 0, 50), last: (1000, 0, 50)))
        disk.add("archived/rollout-d.jsonl", count(total: (1000, 0, 50), last: (1000, 0, 50)))
        #expect(await reader.read([.codex], now: now, calendar: calendar).map(\.tokens.new) == [1050, 1050])
        try FileManager.default.moveItem(
            atPath: "\(disk.root)/codex/2026/12/30/rollout-c.jsonl", toPath: "\(disk.root)/archived/rollout-c.jsonl")
        #expect(await reader.read([.codex], now: now, calendar: calendar).map(\.tokens.new) == [1050, 1050])
    }
}

@Suite struct UsageBoardTests {
    private func entry(_ hour: Int, _ place: String, _ new: Int, _ tool: AITool = .claude) -> UsageEntry {
        let date = calendar.date(bySettingHour: hour, minute: 30, second: 0, of: now)!
        return UsageEntry(tool: tool, date: date, place: place, tokens: Tokens(output: new))
    }

    @Test func putsTheSmallOnesTogether() {
        let entries = (1...8).map { entry(9, "p\($0)", $0 * 10) }
        let board = UsageBoard(entries: entries, tools: [.claude], calendar: calendar)
        #expect(board.places.map(\.name) == ["p8", "p7", "p6", "p5", "p4", "Outros 3"])
        #expect(board.places.last?.new == 60)
        #expect(board.places.reduce(0) { $0 + $1.new } == board.total.new)
    }

    @Test func keepsTheOrderOfTheTools() {
        let board = UsageBoard(entries: [entry(9, "a", 1, .codex)], tools: [.codex, .claude], calendar: calendar)
        #expect(board.tools == [.claude, .codex])
        #expect(board.byTool[.claude] == Tokens())
        #expect(board.count(at: 9) == 1)
    }

    @Test func spansTheHoursWithSomething() {
        func span(_ hours: [Int], now: Int) -> ClosedRange<Int> {
            UsageBoard(entries: hours.map { entry($0, "a", 1) }, tools: [.claude], calendar: calendar).span(now: now)
        }
        #expect(span([8, 11], now: 14) == 8...14)
        #expect(span([14], now: 14) == 9...14)
        #expect(span([0], now: 1) == 0...5)
        #expect(span([], now: 10) == 5...10)
        #expect(span([0, 23], now: 23) == 0...23)
    }

    @Test func writesShortNumbers() {
        let words = [
            0: "0", 840: "840", 999: "999", 1000: "1 mil", 12_400: "12 mil", 999_499: "999 mil", 999_500: "1 mi",
            1_310_000: "1,31 mi", 1_500_000: "1,5 mi", 9_994_000: "9,99 mi", 9_996_000: "10 mi", 249_500_000: "250 mi",
            24_950_000: "24,9 mi", 999_500_000: "1 bi", 2_956_000_000: "2,96 bi",
        ]
        for (n, text) in words { #expect(Words.tokens(n) == text) }
    }

    @Test func namesTheProjectOfAFolder() throws {
        let disk = Disk()
        disk.add("work/aurora-web/.git/HEAD", "")
        disk.add("work/aurora-web/src/a.txt", "")
        disk.add(
            "work/aurora-web-checkout/.git", "gitdir: \(disk.root)/work/aurora-web/.git/worktrees/aurora-web-checkout\n"
        )
        disk.add("Documents/aurora-docs/.git/HEAD", "")
        disk.add("Documents/aurora-docs/guides/a.txt", "")
        var names = PlaceNames(home: disk.root)
        #expect(names.name(of: "\(disk.root)/work/aurora-web/src") == "aurora-web")
        #expect(names.name(of: "\(disk.root)/work/aurora-web-checkout") == "aurora-web")
        #expect(names.name(of: "\(disk.root)/work/aurora-api/.claude/worktrees/calm-bird") == "aurora-api")
        // Gone, or never a repository.
        #expect(names.name(of: "\(disk.root)/work/aurora-old") == "aurora-old")
        #expect(names.name(of: disk.root) == "Fora de projetos")
        #expect(names.name(of: "") == "Fora de projetos")
        // macOS would ask for permission to look there.
        #expect(names.name(of: "\(disk.root)/Documents/aurora-docs/guides") == "guides")
    }
}
