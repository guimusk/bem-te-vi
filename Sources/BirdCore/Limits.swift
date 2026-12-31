import Foundation

/// How much of the plan is used, as the agent itself was told by its own service.
public struct PlanLimit: Equatable, Sendable {
    /// Some plans have one for a few hours and another for the week, others only one of them.
    public struct Window: Equatable, Sendable, Identifiable {
        public let minutes: Int
        /// From 0 to 100, or a little more.
        public let used: Double
        public let renews: Date
        public var id: Int { minutes }

        public init(minutes: Int, used: Double, renews: Date) {
            self.minutes = minutes
            self.used = used
            self.renews = renews
        }

        /// In percent. Nil once it has renewed: how much was used since then, nobody told.
        public func left(at now: Date) -> Int? {
            guard now < renews else { return nil }
            let left = min(100, max(0, 100 - used))
            // Zero is only for when there is really nothing.
            return left > 0 ? max(1, Int(left.rounded())) : 0
        }
    }

    /// From here down it is worth saying, even to who isn't looking.
    public static let low = 20
    /// And from here down it is nearly over.
    public static let spent = 10

    public let readAt: Date
    /// The shortest first.
    public let windows: [Window]

    public init(readAt: Date, windows: [Window]) {
        self.readAt = readAt
        self.windows = windows.sorted { $0.minutes < $1.minutes }
    }

    /// The window that ends first the way things are: the one to show when there is room for one.
    public func tightest(at now: Date) -> Window? {
        windows.filter { $0.left(at: now) != nil }.max { $0.used < $1.used }
            ?? windows.max { $0.renews < $1.renews }
    }

    /// When it ends if the rest of the window goes like what has passed. Nil when it lasts, or when it is early to say.
    public func ends(_ window: Window, at now: Date) -> Date? {
        guard let left = window.left(at: now), left > 0, window.used > 0 else { return nil }
        let length = Double(window.minutes) * 60
        let passed = length - window.renews.timeIntervalSince(readAt)
        guard passed >= length / 10 else { return nil }
        let end = readAt.addingTimeInterval(passed * (100 - window.used) / window.used)
        return end > now && end < window.renews ? end : nil
    }
}

/// What the menu bar says about a limit near its end.
public struct LowLimit: Equatable, Sendable {
    public let tool: AITool, window: PlanLimit.Window, left: Int

    /// The lowest of all, when it is low.
    public init?(_ limits: [AITool: PlanLimit], at now: Date) {
        let all = AITool.allCases.flatMap { tool in
            (limits[tool]?.windows ?? []).compactMap { window in window.left(at: now).map { (tool, window, $0) } }
        }
        guard let worst = all.min(by: { $0.2 < $1.2 }), worst.2 <= PlanLimit.low else { return nil }
        (tool, window, left) = worst
    }
}

extension Words {
    private static func parts(_ minutes: Int) -> (name: String, of: String) {
        switch minutes {
        case 7 * 1440: return ("Semana", "da semana")
        case 28 * 1440...31 * 1440: return ("Mês", "do mês")
        case 1440: return ("Dia", "do dia")
        case 60: return ("1 hora", "de 1 hora")
        case let days where days >= 1440 && days % 1440 == 0:
            return ("\(days / 1440) dias", "dos \(days / 1440) dias")
        case let hours where hours >= 60:
            let hours = Int((Double(hours) / 60).rounded())
            return ("\(hours) horas", "das \(hours) horas")
        default: return ("\(minutes) min", "de \(minutes) min")
        }
    }
    /// "Semana", "5 horas"
    public static func window(_ minutes: Int) -> String { parts(minutes).name }
    /// "da semana", "das 5 horas"
    public static func ofWindow(_ minutes: Int) -> String { parts(minutes).of }

    /// "às 15:40", "amanhã, 08:00", "terça, 08:00" or "em 12 de jan"
    public static func moment(_ date: Date, from now: Date, calendar: Calendar = .current) -> String {
        // The services answer with a fraction to go: 07:59:59 is 08:00 to everyone.
        let date = Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 60).rounded() * 60)
        let parts = calendar.dateComponents([.hour, .minute, .weekday, .day, .month], from: date)
        let time = String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
        let days =
            calendar.dateComponents(
                [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)
            ).day ?? 0
        let week = ["domingo", "segunda", "terça", "quarta", "quinta", "sexta", "sábado"]
        let months = ["jan", "fev", "mar", "abr", "mai", "jun", "jul", "ago", "set", "out", "nov", "dez"]
        switch days {
        case 0: return "às \(time)"
        case 1: return "amanhã, \(time)"
        case -1: return "ontem, \(time)"
        case 2...6: return "\(week[((parts.weekday ?? 1) - 1) % 7]), \(time)"
        default: return "em \(parts.day ?? 1) de \(months[((parts.month ?? 1) - 1) % 12])"
        }
    }
}

// MARK: - What the agents tell

/// The file the extension writes from inside Claude Code.
struct ClaudeLimitFile: Decodable {
    struct Window: Decodable {
        let kind: String, percentUsed: Double, resetsAt: String?
    }
    let version: Int, readAt: Double, windows: [Window]
    /// The ones of a gateway are about money, not about the plan.
    private static let minutes = ["five_hour": 300, "seven_day": 7 * 1440]

    var limit: PlanLimit? {
        guard version == 1 else { return nil }
        let known = windows.compactMap { window -> PlanLimit.Window? in
            guard let minutes = Self.minutes[window.kind], let renews = UsageLine.date(window.resetsAt) else {
                return nil
            }
            return .init(minutes: minutes, used: window.percentUsed, renews: renews)
        }
        return known.isEmpty ? nil : PlanLimit(readAt: Date(timeIntervalSince1970: readAt / 1000), windows: known)
    }

    static func read(_ path: String) -> PlanLimit? {
        let file = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard file >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
        var info = stat()
        guard fstat(file, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size < 1 << 16,
            let data = try? handle.readToEnd()
        else { return nil }
        return (try? JSONDecoder().decode(Self.self, from: data))?.limit
    }
}

/// The small extension that lets Claude Code tell the app about the limit. Claude Code loads by itself what is in its
/// folder of skills, so turning it on is putting a folder there and turning it off is taking it out: none of the
/// person's own settings are touched.
public struct ClaudeLink: Sendable {
    public enum Failure: Error, Equatable { case taken, notFound }
    static let name = "bem-te-vi"
    /// The one that names it goes last, so that Claude Code never finds half of it.
    static let files = ["hooks/register.ts", "hooks/hooks.json", ".claude-plugin/plugin.json"]

    /// The extension inside the app.
    let source: String
    let home: String

    public init(source: String, home: String = NSHomeDirectory()) {
        self.source = source
        self.home = home
    }

    /// Where the numbers arrive.
    var inbox: String { "\(home)/Library/Application Support/Bem-te-vi" }
    var file: String { "\(inbox)/claude-limit.json" }
    private var config: String? {
        ["\(home)/.claude", "\(home)/.config/claude"].first { FileManager.default.fileExists(atPath: $0) }
    }
    private var folder: String? { config.map { "\($0)/skills/\(Self.name)" } }

    /// As it is on the disk, because the person may take the folder out by hand.
    public var isOn: Bool {
        struct Manifest: Decodable { let name: String }
        guard let folder, let data = FileManager.default.contents(atPath: "\(folder)/.claude-plugin/plugin.json"),
            let manifest = try? JSONDecoder().decode(Manifest.self, from: data)
        else { return false }
        return manifest.name == Self.name && FileManager.default.fileExists(atPath: "\(folder)/hooks/register.ts")
    }

    public func turnOn() throws {
        guard let folder else { throw Failure.notFound }
        // A skill of the person's own with the same name stays as it is.
        guard isOn || !FileManager.default.fileExists(atPath: folder) else { throw Failure.taken }
        try FileManager.default.createDirectory(atPath: inbox, withIntermediateDirectories: true)
        do {
            for name in Self.files {
                let target = URL(filePath: "\(folder)/\(name)")
                let data = try Data(contentsOf: URL(filePath: "\(source)/\(name)"))
                if (try? Data(contentsOf: target)) == data { continue }
                try FileManager.default.createDirectory(
                    at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: target, options: .atomic)
            }
        } catch {
            // Without its name nothing would know that it is ours the next time.
            if !isOn { try? FileManager.default.removeItem(atPath: folder) }
            throw error
        }
    }

    public func turnOff() throws {
        if isOn, let folder { try FileManager.default.removeItem(atPath: folder) }
        try? FileManager.default.removeItem(atPath: file)
    }

    /// The app may have been updated since it was turned on.
    func update() { if isOn { try? turnOn() } }
}
