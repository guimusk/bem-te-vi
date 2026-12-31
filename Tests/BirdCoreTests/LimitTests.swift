import Foundation
import Testing

@testable import BirdCore

private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
    return calendar
}()
private func at(_ text: String) -> Date { try! Date(text, strategy: .iso8601) }
/// A Wednesday, 14h in São Paulo.
private let now = at("2026-12-30T17:00:00Z")
private let day = 86400.0

private func window(_ minutes: Int, used: Double, in seconds: Double) -> PlanLimit.Window {
    .init(minutes: minutes, used: used, renews: now.addingTimeInterval(seconds))
}

private final class Disk {
    let root = NSTemporaryDirectory() + "limit-\(UUID().uuidString)"
    init() { add("app/hooks/hooks.json", "{}") }
    deinit { try? FileManager.default.removeItem(atPath: root) }
    func add(_ name: String, _ text: String) {
        let path = "\(root)/\(name)"
        try! FileManager.default.createDirectory(
            atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try! Data(text.utf8).write(to: URL(filePath: path))
    }
    func has(_ name: String) -> Bool { FileManager.default.fileExists(atPath: "\(root)/\(name)") }
    func text(_ name: String) -> String? { try? String(contentsOfFile: "\(root)/\(name)", encoding: .utf8) }
    /// With the extension inside the app.
    var link: ClaudeLink {
        add("app/hooks/register.ts", "one")
        add("app/.claude-plugin/plugin.json", #"{"name":"bem-te-vi"}"#)
        return ClaudeLink(source: "\(root)/app", home: "\(root)/home")
    }
}

@Suite struct PlanLimitTests {
    @Test func tellsWhatIsLeft() {
        #expect(window(300, used: 63, in: 60).left(at: now) == 37)
        #expect(window(300, used: 0, in: 60).left(at: now) == 100)
        // Not over until it is over.
        #expect(window(300, used: 99.8, in: 60).left(at: now) == 1)
        #expect(window(300, used: 100, in: 60).left(at: now) == 0)
        #expect(window(300, used: 104, in: 60).left(at: now) == 0)
        // Renewed since: nobody told how much was used.
        #expect(window(300, used: 63, in: 0).left(at: now) == nil)
    }

    @Test func showsTheTightestWindow() {
        let five = window(300, used: 20, in: 3600)
        let week = window(10080, used: 70, in: 3 * day)
        #expect(PlanLimit(readAt: now, windows: [week, five]).windows.map(\.minutes) == [300, 10080])
        #expect(PlanLimit(readAt: now, windows: [five, week]).tightest(at: now) == week)
        // The one that renewed gives way to the one that is still known.
        let old = window(300, used: 95, in: -60)
        #expect(PlanLimit(readAt: now, windows: [old, week]).tightest(at: now) == week)
        #expect(PlanLimit(readAt: now, windows: [old]).tightest(at: now) == old)
    }

    @Test func guessesWhenItEnds() {
        func ends(_ window: PlanLimit.Window) -> Date? {
            PlanLimit(readAt: now, windows: [window]).ends(window, at: now)
        }
        // Three of the five hours, 90%: what is left lasts 20 minutes more.
        #expect(ends(window(300, used: 90, in: 2 * 3600)) == now.addingTimeInterval(20 * 60))
        // It lasts until it renews.
        #expect(ends(window(300, used: 50, in: 2 * 3600)) == nil)
        // The first minutes say nothing.
        #expect(ends(window(300, used: 9, in: 4.8 * 3600)) == nil)
        #expect(ends(window(300, used: 100, in: 3600)) == nil)
        #expect(ends(window(300, used: 0, in: 3600)) == nil)
    }

    @Test func warnsOnlyNearTheEnd() {
        let claude = PlanLimit(
            readAt: now, windows: [window(300, used: 80, in: 3600), window(10080, used: 40, in: day)])
        let codex = PlanLimit(readAt: now, windows: [window(10080, used: 91, in: day)])
        #expect(LowLimit([.claude: claude], at: now)?.left == 20)
        #expect(LowLimit([.claude: claude, .codex: codex], at: now)?.tool == .codex)
        #expect(LowLimit([.claude: claude], at: now.addingTimeInterval(3600)) == nil)
        #expect(LowLimit([:], at: now) == nil)
    }

    @Test func namesTheWindows() {
        #expect(
            [60, 90, 300, 1440, 4320, 10080, 43200].map(Words.window) == [
                "1 hora", "2 horas", "5 horas", "Dia", "3 dias", "Semana", "Mês",
            ])
        #expect([300, 10080, 43200].map(Words.ofWindow) == ["das 5 horas", "da semana", "do mês"])
    }

    @Test func tellsWhen() {
        func words(_ date: String) -> String { Words.moment(at(date), from: now, calendar: calendar) }
        #expect(words("2026-12-30T18:40:00Z") == "às 15:40")
        #expect(words("2026-12-31T11:00:00Z") == "amanhã, 08:00")
        // A second to go.
        #expect(words("2027-01-05T10:59:59Z") == "terça, 08:00")
        #expect(words("2027-01-06T11:00:00Z") == "em 6 de jan")
        #expect(words("2026-12-29T17:00:00Z") == "ontem, 14:00")
    }
}

@Suite struct ClaudeLinkTests {
    private func limit(_ text: String) -> PlanLimit? {
        let disk = Disk()
        disk.add("limit.json", text)
        return ClaudeLimitFile.read("\(disk.root)/limit.json")
    }

    @Test func readsWhatTheExtensionWrites() {
        let read = limit(
            #"{"version":1,"readAt":1798650000000,"windows":[{"kind":"seven_day","percentUsed":63,"resetsAt":"2027-01-05T11:00:00.000Z"},{"kind":"five_hour","percentUsed":9.5,"resetsAt":"2026-12-30T18:40:00Z"},{"kind":"spend_limit","percentUsed":120,"resetsAt":"2027-01-01T00:00:00Z"}]}"#
        )
        #expect(read?.readAt == now)
        #expect(read?.windows.map(\.minutes) == [300, 10080])
        #expect(read?.windows.last == .init(minutes: 10080, used: 63, renews: at("2027-01-05T11:00:00Z")))
    }

    @Test func ignoresWhatItDoesNotKnow() {
        #expect(limit("") == nil)
        #expect(limit(#"{"version":1,"readAt":17"#) == nil)
        #expect(limit(#"{"version":2,"readAt":1,"windows":[]}"#) == nil)
        #expect(limit(#"{"version":1,"readAt":1,"windows":[{"kind":"five_hour","percentUsed":3}]}"#) == nil)
        #expect(ClaudeLimitFile.read("/nowhere") == nil)
    }

    @Test func turnsOnAndOff() throws {
        let disk = Disk()
        let link = disk.link
        // Without Claude Code there is nowhere to put it.
        #expect(throws: ClaudeLink.Failure.notFound) { try link.turnOn() }
        disk.add("home/.claude/skills/other/SKILL.md", "mine")
        #expect(!link.isOn)
        try link.turnOn()
        #expect(link.isOn)
        #expect(disk.text("home/.claude/skills/bem-te-vi/hooks/register.ts") == "one")
        #expect(disk.has("home/Library/Application Support/Bem-te-vi"))
        disk.add("home/Library/Application Support/Bem-te-vi/claude-limit.json", "{}")
        try link.turnOff()
        #expect(!link.isOn)
        #expect(!disk.has("home/.claude/skills/bem-te-vi"))
        #expect(!disk.has("home/Library/Application Support/Bem-te-vi/claude-limit.json"))
        #expect(disk.text("home/.claude/skills/other/SKILL.md") == "mine")
    }

    @Test func bringsAnOldOneUpToDate() throws {
        let disk = Disk()
        let link = disk.link
        disk.add("home/.claude/settings.json", "{}")
        link.update()
        #expect(!link.isOn)
        try link.turnOn()
        disk.add("app/hooks/register.ts", "two")
        link.update()
        #expect(disk.text("home/.claude/skills/bem-te-vi/hooks/register.ts") == "two")
        #expect(disk.text("home/.claude/settings.json") == "{}")
    }

    @Test func leavesAnotherOneWithTheSameNameAlone() throws {
        let disk = Disk()
        let link = disk.link
        disk.add("home/.claude/skills/bem-te-vi/SKILL.md", "mine")
        #expect(throws: ClaudeLink.Failure.taken) { try link.turnOn() }
        try link.turnOff()
        #expect(disk.text("home/.claude/skills/bem-te-vi/SKILL.md") == "mine")
    }

    @Test func leavesNothingBehindWhenItFails() throws {
        let disk = Disk()
        let link = disk.link
        disk.add("home/.claude/settings.json", "{}")
        try FileManager.default.removeItem(atPath: "\(disk.root)/app/.claude-plugin/plugin.json")
        #expect(throws: (any Error).self) { try link.turnOn() }
        #expect(!disk.has("home/.claude/skills/bem-te-vi"))
    }

    /// From the switch to the number in the menu bar, and back.
    @Test @MainActor func reachesTheMonitor() async throws {
        let disk = Disk()
        let link = disk.link
        disk.add("home/.claude/settings.json", "{}")
        let usage = UsageMonitor(tools: [], folders: UsageFolders([:]), claude: link)
        usage.start()
        #expect(usage.shown.isEmpty)
        usage.link(true)
        #expect(usage.isLinked && usage.shown == [.claude] && usage.linkFailure == nil)
        let renews = Date.now.addingTimeInterval(3600).formatted(.iso8601)
        disk.add(
            "home/Library/Application Support/Bem-te-vi/claude-limit.json",
            #"{"version":1,"readAt":1798650000000,"windows":[{"kind":"five_hour","percentUsed":91,"resetsAt":"\#(renews)"}]}"#
        )
        usage.refresh()
        for _ in 0..<200 where usage.low == nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(usage.low?.left == 9)
        usage.link(false)
        #expect(!usage.isLinked && usage.limits.isEmpty && usage.low == nil && usage.shown.isEmpty)
        // A skill of the person's own is in its place.
        disk.add("home/.claude/skills/bem-te-vi/SKILL.md", "mine")
        usage.link(true)
        #expect(!usage.isLinked && usage.linkFailure == .taken)
        usage.stop()
    }

    /// The real one, as it goes in the app.
    @Test func hasEveryFile() {
        let root = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Resources")
        for name in ClaudeLink.files {
            #expect(FileManager.default.fileExists(atPath: root.appending(path: "claude-extension/\(name)").path))
        }
    }
}

@Suite struct CodexLimitTests {
    private func line(_ time: String, used: Double, id: String = "codex", minutes: Int = 10080) -> String {
        #"{"timestamp":"\#(time)","type":"event_msg","payload":{"type":"token_count","info":null,"rate_limits":{"limit_id":"\#(id)","primary":{"used_percent":\#(used),"window_minutes":\#(minutes),"resets_at":1799146800},"secondary":null,"plan_type":"plus"}}}"#
            + "\n"
    }
    private func reader(_ disk: Disk) -> UsageReader {
        UsageReader(folders: UsageFolders([.codex: ["\(disk.root)/codex"]]), names: PlaceNames(home: disk.root))
    }
    private func touch(_ disk: Disk, _ name: String, _ date: Date) {
        try! FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: "\(disk.root)/\(name)")
    }

    @Test func keepsTheLatestOfAllSessions() async {
        let disk = Disk()
        disk.add("codex/a.jsonl", line("2026-12-30T16:00:00.000Z", used: 40))
        disk.add(
            "codex/b.jsonl",
            line("2026-12-30T15:00:00.000Z", used: 30)
                // A model with a limit of its own.
                + line("2026-12-30T16:30:00.000Z", used: 99, id: "codex_other"))
        for name in ["a", "b"] { touch(disk, "codex/\(name).jsonl", now) }
        let reader = reader(disk)
        #expect(await reader.read([.codex], now: now, calendar: calendar).isEmpty)
        let limit = await reader.codexLimit
        #expect(limit?.windows == [.init(minutes: 10080, used: 40, renews: at("2027-01-05T11:00:00Z"))])
        #expect(limit?.readAt == at("2026-12-30T16:00:00Z"))
        // Midnight doesn't renew it.
        _ = await reader.read([.codex], now: now.addingTimeInterval(day), calendar: calendar)
        #expect(await reader.codexLimit == limit)
        _ = await reader.read([], now: now, calendar: calendar)
        #expect(await reader.codexLimit == nil)
    }

    @Test func looksBackWhenTodayHasNothing() async {
        let disk = Disk()
        disk.add("codex/a.jsonl", line("2026-12-27T16:00:00.000Z", used: 10))
        disk.add(
            "codex/b.jsonl", line("2026-12-28T15:00:00.000Z", used: 30) + line("2026-12-28T16:00:00.000Z", used: 35))
        touch(disk, "codex/a.jsonl", now.addingTimeInterval(-3 * day))
        touch(disk, "codex/b.jsonl", now.addingTimeInterval(-2 * day))
        let reader = reader(disk)
        #expect(await reader.read([.codex], now: now, calendar: calendar).isEmpty)
        #expect(await reader.codexLimit?.windows.first?.used == 35)
    }

    @Test func leavesOutWhatAForkCopied() async {
        let disk = Disk()
        disk.add(
            "codex/a.jsonl",
            #"{"timestamp":"2026-12-30T16:00:00.000Z","type":"session_meta","payload":{"cwd":"/tmp/a","forked_from_id":"p"}}"#
                + "\n" + line("2026-12-30T16:00:00.010Z", used: 5))
        disk.add("codex/b.jsonl", line("2026-12-30T15:00:00.000Z", used: 30))
        for name in ["a", "b"] { touch(disk, "codex/\(name).jsonl", now) }
        let reader = reader(disk)
        _ = await reader.read([.codex], now: now, calendar: calendar)
        #expect(await reader.codexLimit?.windows.first?.used == 30)
    }
}
