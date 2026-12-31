import Foundation

/// A coding agent that writes down on this Mac how many tokens each answer used.
public enum AITool: String, CaseIterable, Codable, Sendable, Identifiable {
    case claude, codex
    public var id: Self { self }
    public var name: String { self == .claude ? "Claude Code" : "Codex" }
}

public struct Tokens: Equatable, Sendable {
    /// What was sent for the first time, whether or not it was kept in the cache for later.
    public var input: Int
    public var output: Int
    /// Read again from the cache. Every answer rereads the whole conversation, so it dwarfs the others and costs a
    /// fraction of them: it is counted apart.
    public var reread: Int

    public init(input: Int = 0, output: Int = 0, reread: Int = 0) {
        self.input = input
        self.output = output
        self.reread = reread
    }

    public var new: Int { input + output }

    static func + (a: Tokens, b: Tokens) -> Tokens {
        Tokens(input: a.input + b.input, output: a.output + b.output, reread: a.reread + b.reread)
    }
}

/// One answer of an agent: when, in which folder and how much. Nothing of what was said.
public struct UsageEntry: Equatable, Sendable {
    public var tool: AITool
    public var date: Date
    /// The project, by name.
    public var place: String
    public var tokens: Tokens

    public init(tool: AITool, date: Date, place: String, tokens: Tokens) {
        self.tool = tool
        self.date = date
        self.place = place
        self.tokens = tokens
    }
}

/// The numbers of a day, ready to be shown.
public struct UsageBoard: Equatable, Sendable {
    public struct Place: Equatable, Sendable, Identifiable {
        public let name: String, new: Int
        public var id: String { name }
    }
    /// More than this and the names nobody looks at would fill the page.
    static let placeLimit = 6

    /// The ones being counted, always in the same order.
    public let tools: [AITool]
    public let total: Tokens
    public let byTool: [AITool: Tokens]
    /// New tokens in each hour of the day.
    public let hours: [AITool: [Int]]
    /// Who used the most first, and the small ones together at the end.
    public let places: [Place]

    public init(entries: some Sequence<UsageEntry>, tools: Set<AITool>, calendar: Calendar = .current) {
        self.tools = AITool.allCases.filter(tools.contains)
        var byTool: [AITool: Tokens] = [:]
        var hours: [AITool: [Int]] = [:]
        var places: [String: Int] = [:]
        for tool in self.tools {
            byTool[tool] = Tokens()
            hours[tool] = Array(repeating: 0, count: 24)
        }
        for entry in entries where tools.contains(entry.tool) {
            byTool[entry.tool, default: Tokens()] = byTool[entry.tool, default: Tokens()] + entry.tokens
            hours[entry.tool]?[calendar.component(.hour, from: entry.date)] += entry.tokens.new
            places[entry.place, default: 0] += entry.tokens.new
        }
        self.byTool = byTool
        self.hours = hours
        total = byTool.values.reduce(Tokens(), +)
        let sorted = places.filter { $0.value > 0 }.sorted { ($1.value, $0.key) < ($0.value, $1.key) }
            .map { Place(name: $0.key, new: $0.value) }
        if sorted.count > Self.placeLimit {
            let rest = sorted.dropFirst(Self.placeLimit - 1)
            self.places =
                sorted.prefix(Self.placeLimit - 1)
                + [Place(name: "Outros \(rest.count)", new: rest.reduce(0) { $0 + $1.new })]
        } else {
            self.places = sorted
        }
    }

    public func count(at hour: Int) -> Int { tools.reduce(0) { $0 + (hours[$1]?[hour] ?? 0) } }

    /// From the first hour with something to the hour it is now, and never so few that the chart is one wide block.
    public func span(now: Int) -> ClosedRange<Int> {
        let last = max(now, (0..<24).last { count(at: $0) > 0 } ?? now)
        let first = (0..<24).first { count(at: $0) > 0 } ?? last
        let start = max(0, min(first, last - 5))
        return start...max(last, min(23, start + 5))
    }
}

extension Words {
    /// "840", "12 mil", "1,31 mi": three digits at most, which is all anyone reads of a number like this.
    public static func tokens(_ n: Int) -> String {
        func short(_ value: Double) -> String {
            let digits = value < 9.995 ? 2 : value < 99.95 ? 1 : 0
            var text = String(format: "%.\(digits)f", value)
            if text.contains(".") {
                while text.hasSuffix("0") { text.removeLast() }
                if text.hasSuffix(".") { text.removeLast() }
            }
            return text.replacingOccurrences(of: ".", with: ",")
        }
        switch n {
        case ..<1000: return "\(max(0, n))"
        case ..<999_500: return "\(Int((Double(n) / 1000).rounded())) mil"
        case ..<999_500_000: return "\(short(Double(n) / 1e6)) mi"
        default: return "\(short(Double(n) / 1e9)) bi"
        }
    }
}

// MARK: - What the files say

/// Both agents write one JSON object per line. Only the fields named here are kept: the conversation is in the same
/// lines and is dropped as soon as each one is read.
enum UsageLine {
    struct Claude: Decodable {
        struct Message: Decodable {
            struct Usage: Decodable {
                let input: Int?, output: Int?, cached: Int?, reread: Int?
                enum CodingKeys: String, CodingKey {
                    case input = "input_tokens"
                    case output = "output_tokens"
                    case cached = "cache_creation_input_tokens"
                    case reread = "cache_read_input_tokens"
                }
            }
            let id: String?, usage: Usage?
        }
        let type: String, timestamp: String?, cwd: String?, message: Message?

        /// The same answer is written once for each of its parts, always with the whole usage: `id` tells them apart.
        var answer: (id: String, tokens: Tokens)? {
            guard type == "assistant", let id = message?.id, let usage = message?.usage else { return nil }
            return (
                id,
                Tokens(
                    input: (usage.input ?? 0) + (usage.cached ?? 0),
                    output: usage.output ?? 0, reread: usage.reread ?? 0)
            )
        }
    }

    struct Codex: Decodable {
        struct Usage: Decodable, Equatable {
            let input: Int, output: Int, cached: Int?
            enum CodingKeys: String, CodingKey {
                case input = "input_tokens"
                case output = "output_tokens"
                case cached = "cached_input_tokens"
            }

            /// Codex counts the cached part inside the input.
            var tokens: Tokens {
                let cached = min(self.cached ?? 0, input)
                return Tokens(input: input - cached, output: output, reread: cached)
            }
        }
        struct Info: Decodable {
            let total: Usage?, last: Usage?
            enum CodingKeys: String, CodingKey {
                case total = "total_token_usage"
                case last = "last_token_usage"
            }
        }
        struct Limits: Decodable {
            struct Window: Decodable {
                let used: Double, minutes: Int?, renews: Double?
                enum CodingKeys: String, CodingKey {
                    case used = "used_percent"
                    case minutes = "window_minutes"
                    case renews = "resets_at"
                }
            }
            let id: String?, primary: Window?, secondary: Window?
            enum CodingKeys: String, CodingKey {
                case id = "limit_id"
                case primary, secondary
            }

            /// Some models have a limit of their own, under another name: only the plan's counts.
            func limit(readAt date: Date) -> PlanLimit? {
                guard id == nil || id == "codex" else { return nil }
                let windows = [primary, secondary].compactMap { window -> PlanLimit.Window? in
                    guard let window, let minutes = window.minutes, minutes > 0, let renews = window.renews else {
                        return nil
                    }
                    return .init(minutes: minutes, used: window.used, renews: Date(timeIntervalSince1970: renews))
                }
                return windows.isEmpty ? nil : PlanLimit(readAt: date, windows: windows)
            }
        }
        struct Payload: Decodable {
            let type: String?, cwd: String?, info: Info?, parent: String?, limits: Limits?
            // The same names may hold something else in the other kinds of line.
            enum Key: String, CodingKey {
                case type, cwd, info
                case parent = "forked_from_id"
                case limits = "rate_limits"
            }
            init(from decoder: any Decoder) throws {
                let box = try decoder.container(keyedBy: Key.self)
                type = try? box.decode(String.self, forKey: .type)
                cwd = try? box.decode(String.self, forKey: .cwd)
                info = try? box.decode(Info.self, forKey: .info)
                parent = try? box.decode(String.self, forKey: .parent)
                limits = try? box.decode(Limits.self, forKey: .limits)
            }
        }
        let type: String, timestamp: String?, payload: Payload?
    }

    static func date(_ text: String?) -> Date? {
        guard let text else { return nil }
        return (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
            ?? (try? Date(text, strategy: Date.ISO8601FormatStyle()))
    }
}

/// The name of the project a folder belongs to.
struct PlaceNames {
    private var known: [String: String] = [:]
    private let home: String

    init(home: String = NSHomeDirectory()) { self.home = home }

    mutating func name(of folder: String) -> String {
        if let name = known[folder] { return name }
        let name = find(folder)
        known[folder] = name
        return name
    }

    /// Several worktrees of a repository are one project: git keeps in each of them the way to the main one.
    private func find(_ folder: String) -> String {
        // Where Claude Code puts the worktrees it creates.
        if let mark = folder.range(of: "/.claude/worktrees/") { return Self.last(String(folder[..<mark.lowerBound])) }
        var place = folder
        while place.count > 1, place != home, mayLook(place) {
            let git = place + "/.git"
            var isFolder: ObjCBool = false
            if FileManager.default.fileExists(atPath: git, isDirectory: &isFolder) {
                if !isFolder.boolValue, let text = try? String(contentsOfFile: git, encoding: .utf8),
                    let end = text.range(of: "/.git/worktrees/"), text.hasPrefix("gitdir: ")
                {
                    return Self.last(String(text[text.index(text.startIndex, offsetBy: 8)..<end.lowerBound]))
                }
                return Self.last(place)
            }
            place = (place as NSString).deletingLastPathComponent
        }
        return folder == home || folder == "/" ? "Fora de projetos" : Self.last(folder)
    }

    /// Looking inside these makes macOS ask the person for permission, which a name isn't worth.
    private func mayLook(_ folder: String) -> Bool {
        let kept = ["Desktop", "Documents", "Downloads", "Library", "Movies", "Music", "Pictures"].map {
            "\(home)/\($0)"
        }
        return !(kept + ["/Volumes", "/Network"]).contains { folder == $0 || folder.hasPrefix($0 + "/") }
    }

    private static func last(_ folder: String) -> String {
        let name = (folder as NSString).lastPathComponent
        return name.isEmpty ? "Fora de projetos" : name
    }
}
