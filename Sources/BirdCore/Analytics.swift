import Foundation

/// A commit in the numbers of the analytics. Of the people, it only keeps whether it was the person using the app.
public struct Effort: Sendable, Equatable {
    /// What the commit is, from the word many projects start their titles with.
    public enum Kind: CaseIterable, Sendable {
        case feature, fix, upkeep, text, other

        public init(title: String) {
            let word = title.firstMatch(of: #/^\s*([A-Za-z]+)(\([^)]*\))?!?:/#).map { $0.1.lowercased() }
            self =
                switch word {
                case "feat", "feature": .feature
                case "fix", "hotfix", "bugfix": .fix
                case "docs", "doc", "copy", "i18n": .text
                case "chore", "refactor", "test", "tests", "build", "ci", "style", "perf", "revert", "deps": .upkeep
                default: .other
                }
        }
    }

    public let id: String, isMine: Bool, kind: Kind
    /// In lower case, as in `Follow.id`.
    public let repo: String
    /// The day it began and the hour, in the person's time zone.
    public let day: Date, hour: Int

    public init(
        id: String, repo: String, date: Date, isMine: Bool, kind: Kind = .other, calendar: Calendar = .current
    ) {
        self.id = id
        self.repo = repo.lowercased()
        self.isMine = isMine
        self.kind = kind
        day = calendar.startOfDay(for: date)
        hour = calendar.component(.hour, from: date)
    }
}

/// A run of GitHub Actions that ended.
public struct RunFact: Sendable, Equatable {
    public let id: Int64, repo: String, started: Date, seconds: Double, outcome: Run.Outcome, isMine: Bool
    public init(id: Int64, repo: String, started: Date, seconds: Double, outcome: Run.Outcome, isMine: Bool) {
        self.id = id
        self.repo = repo.lowercased()
        self.started = started
        self.seconds = seconds
        self.outcome = outcome
        self.isMine = isMine
    }
}

public struct PullFact: Sendable, Equatable {
    public let id: String, repo: String, opened: Date, merged: Date?, isMine: Bool
    public init(id: String, repo: String, opened: Date, merged: Date?, isMine: Bool) {
        self.id = id
        self.repo = repo.lowercased()
        self.opened = opened
        self.merged = merged
        self.isMine = isMine
    }
}

/// How far back to look. The columns of each one are whole: days, weeks or groups of four weeks.
public enum Period: Int, CaseIterable, Sendable {
    case month = 30
    case quarter = 91
    case year = 364

    var step: Int { self == .month ? 1 : self == .quarter ? 7 : 28 }

    public func start(now: Date, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: 1 - rawValue, to: calendar.startOfDay(for: now)) ?? now
    }

    public func columns(now: Date, calendar: Calendar = .current) -> [DateInterval] {
        let start = start(now: now, calendar: calendar)
        return stride(from: 0, to: rawValue, by: step).compactMap { day in
            guard let from = calendar.date(byAdding: .day, value: day, to: start),
                let to = calendar.date(byAdding: .day, value: step, to: from)
            else { return nil }
            return DateInterval(start: from, end: to)
        }
    }
}

/// Whose work and where. The team is always everyone together: there are no numbers for one teammate.
public struct Scope: Sendable, Equatable {
    public enum Who: CaseIterable, Sendable { case me, everyone }
    public var who: Who
    /// In lower case. Nil is every project.
    public var repo: String?

    public init(who: Who = .me, repo: String? = nil) {
        self.who = who
        self.repo = repo
    }

    func has(repo: String, isMine: Bool) -> Bool {
        (who == .everyone || isMine) && (self.repo == nil || self.repo == repo)
    }
}

/// The time split in columns, to find the one of each date.
struct Slots {
    private let edges: [Date], end: Date
    var count: Int { edges.count }

    init(_ columns: [DateInterval]) {
        edges = columns.map(\.start)
        end = columns.last?.end ?? .distantPast
    }

    subscript(date: Date) -> Int? {
        guard let first = edges.first, date >= first, date < end else { return nil }
        var (low, high) = (0, edges.count - 1)
        while low < high {
            let middle = (low + high + 1) / 2
            if edges[middle] <= date { low = middle } else { high = middle - 1 }
        }
        return low
    }
}

func median(_ values: [Double]) -> Double? {
    guard !values.isEmpty else { return nil }
    let sorted = values.sorted()
    let middle = sorted.count / 2
    return sorted.count % 2 == 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
}

// MARK: - The views

/// A year of days, the last one being today.
public struct YearBoard: Sendable, Equatable {
    public struct Day: Sendable, Equatable {
        public let date: Date, count: Int
    }
    public struct Month: Sendable, Equatable {
        public let start: Date, count: Int
    }

    public let days: [Day], months: [Month], total: Int, active: Int
    /// The longest row of working days. A weekend neither counts nor breaks it.
    public let streak: Int
    public let best: Day?
    /// How much more than in the year before, in percent. Nil when there is nothing to compare with.
    public let growth: Int?

    public static func start(now: Date, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: -364, to: calendar.startOfDay(for: now)) ?? now
    }

    /// `counts` by the start of each day.
    public init(counts: [Date: Int], before: Int? = nil, now: Date, calendar: Calendar = .current) {
        let first = Self.start(now: now, calendar: calendar)
        days = (0..<365).compactMap { i in
            calendar.date(byAdding: .day, value: i, to: first).map { Day(date: $0, count: counts[$0] ?? 0) }
        }
        total = days.reduce(0) { $0 + $1.count }
        active = days.count { $0.count > 0 }
        var months: [Month] = []
        var row = 0
        var longest = 0
        for (i, day) in days.enumerated() {
            let month = calendar.dateInterval(of: .month, for: day.date)?.start ?? day.date
            if months.last?.start == month {
                months[months.count - 1] = Month(start: month, count: months[months.count - 1].count + day.count)
            } else {
                months.append(Month(start: month, count: day.count))
            }
            guard !calendar.isDateInWeekend(day.date) else { continue }
            if day.count > 0 { row += 1 } else if i < days.count - 1 { row = 0 }
            longest = max(longest, row)
        }
        // The oldest one is usually only a piece of a month.
        self.months = Array(months.suffix(12))
        streak = longest
        best = days.max { $0.count < $1.count }.flatMap { $0.count > 0 ? $0 : nil }
        growth = before.flatMap { [total] in
            $0 > 0 ? Int(((Double(total) / Double($0) - 1) * 100).rounded()) : nil
        }
    }

    public init(_ efforts: [Effort], scope: Scope, now: Date, calendar: Calendar = .current) {
        var counts: [Date: Int] = [:]
        for it in efforts where scope.has(repo: it.repo, isMine: it.isMine) { counts[it.day, default: 0] += 1 }
        self.init(counts: counts, now: now, calendar: calendar)
    }

    /// From 0, nothing, to 4. One day far above the others doesn't leave them all pale.
    public func level(_ count: Int) -> Int { heat(count, most: Double(best?.count ?? 1) * 0.85) }

    /// Where the work of a day went, the most first.
    public static func projects(of day: Date, in efforts: [Effort], scope: Scope) -> [Share<String>] {
        var counts: [String: Int] = [:]
        for it in efforts where it.day == day && scope.has(repo: it.repo, isMine: it.isMine) {
            counts[it.repo, default: 0] += 1
        }
        return Share.sorted(counts)
    }
}

func heat(_ count: Int, most: Double) -> Int {
    count == 0 ? 0 : min(4, 1 + Int(Double(count) / max(1, most) * 5))
}

public struct Share<Key: Hashable & Sendable>: Sendable, Equatable {
    public let key: Key, count: Int
    public init(key: Key, count: Int) {
        self.key = key
        self.count = count
    }

    static func sorted(_ counts: [Key: Int]) -> [Share] where Key: Comparable {
        counts.filter { $0.value > 0 }.map { Share(key: $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.key < $1.key }
    }
}

/// When the work happens.
public struct RhythmBoard: Sendable, Equatable {
    /// By weekday, Sunday first, and hour.
    public let grid: [[Int]]
    public let columns: [Int], total: Int
    public let topHour: Int?, topDay: Int?
    /// In percent.
    public let weekend: Int
    private let most: Int

    public init(_ efforts: [Effort], scope: Scope, period: Period, now: Date, calendar: Calendar = .current) {
        let slots = Slots(period.columns(now: now, calendar: calendar))
        var grid = Array(repeating: Array(repeating: 0, count: 24), count: 7)
        var columns = Array(repeating: 0, count: slots.count)
        var weekdays: [Date: Int] = [:]
        for it in efforts where scope.has(repo: it.repo, isMine: it.isMine) {
            guard let slot = slots[it.day] else { continue }
            let weekday = weekdays[it.day] ?? calendar.component(.weekday, from: it.day) - 1
            weekdays[it.day] = weekday
            columns[slot] += 1
            grid[weekday][it.hour] += 1
        }
        self.grid = grid
        self.columns = columns
        total = columns.reduce(0, +)
        most = grid.joined().max() ?? 0
        let days = grid.map { $0.reduce(0, +) }
        let hours = (0..<24).map { hour in grid.reduce(0) { $0 + $1[hour] } }
        func top(_ list: [Int]) -> Int? { list.max().flatMap { $0 > 0 ? list.firstIndex(of: $0) : nil } }
        topHour = top(hours)
        topDay = top(days)
        weekend = total == 0 ? 0 : Int((Double(days[0] + days[6]) / Double(total) * 100).rounded())
    }

    public func level(_ count: Int) -> Int { heat(count, most: Double(most)) }
}

/// Where the work goes and what it is.
public struct ProjectsBoard: Sendable, Equatable {
    public let projects: [Share<String>], kinds: [Share<Effort.Kind>], total: Int
    /// The columns of each project.
    public let columns: [String: [Int]]

    public init(_ efforts: [Effort], scope: Scope, period: Period, now: Date, calendar: Calendar = .current) {
        let slots = Slots(period.columns(now: now, calendar: calendar))
        var columns: [String: [Int]] = [:]
        var kinds: [Effort.Kind: Int] = [:]
        for it in efforts where scope.has(repo: it.repo, isMine: it.isMine) {
            guard let slot = slots[it.day] else { continue }
            columns[it.repo, default: Array(repeating: 0, count: slots.count)][slot] += 1
            kinds[it.kind, default: 0] += 1
        }
        self.columns = columns
        projects = Share.sorted(columns.mapValues { $0.reduce(0, +) })
        // The ones without a known word come last, however many they are.
        let known = Effort.Kind.allCases.filter { $0 != .other }.map { Share(key: $0, count: kinds[$0] ?? 0) }
        self.kinds = (known.sorted { $0.count > $1.count } + [Share(key: .other, count: kinds[.other] ?? 0)])
            .filter { $0.count > 0 }
        total = kinds.values.reduce(0, +)
    }
}

/// The runs that passed or failed. The cancelled and skipped ones say nothing about the code.
public struct RunsBoard: Sendable, Equatable {
    public struct Column: Sendable, Equatable {
        public var passed = 0, failed = 0
        /// How long a run took, in the middle of the others. Nil without runs.
        public var seconds: Double?
        public init(passed: Int = 0, failed: Int = 0, seconds: Double? = nil) {
            self.passed = passed
            self.failed = failed
            self.seconds = seconds
        }
    }
    public let columns: [Column], passed: Int, failed: Int
    public let seconds: Double?, spent: Double
    /// The latest ones that failed, the newest first.
    public let failures: [RunFact]

    public var total: Int { passed + failed }
    /// In percent, rounded down: 100% only when none failed.
    public var rate: Int? { total == 0 ? nil : passed * 100 / total }

    public init(_ runs: [RunFact], scope: Scope, period: Period, now: Date, calendar: Calendar = .current) {
        let slots = Slots(period.columns(now: now, calendar: calendar))
        var columns = Array(repeating: Column(), count: slots.count)
        var times = Array(repeating: [Double](), count: slots.count)
        var failures: [RunFact] = []
        for it in runs where scope.has(repo: it.repo, isMine: it.isMine) {
            guard it.outcome == .success || it.outcome == .failure, let slot = slots[it.started] else { continue }
            if it.outcome == .success {
                columns[slot].passed += 1
            } else {
                columns[slot].failed += 1
                failures.append(it)
            }
            times[slot].append(it.seconds)
        }
        for i in columns.indices { columns[i].seconds = median(times[i]) }
        self.columns = columns
        passed = columns.reduce(0) { $0 + $1.passed }
        failed = columns.reduce(0) { $0 + $1.failed }
        let all = times.flatMap(\.self)
        seconds = median(all)
        spent = all.reduce(0, +)
        self.failures = failures.sorted { $0.started > $1.started }
    }
}

public struct PullsBoard: Sendable, Equatable {
    public enum Wait: Int, CaseIterable, Sendable {
        case hour, morning, day, days, longer
        init(_ seconds: Double) {
            switch seconds / 3600 {
            case ..<1: self = .hour
            case ..<4: self = .morning
            case ..<24: self = .day
            case ..<72: self = .days
            default: self = .longer
            }
        }
    }
    public struct Column: Sendable, Equatable {
        public var opened = 0, merged = 0
        public init(opened: Int = 0, merged: Int = 0) {
            self.opened = opened
            self.merged = merged
        }
    }

    public let columns: [Column], opened: Int, merged: Int
    /// Opened in the period and not merged so far.
    public let unmerged: Int
    /// From opening to merging, in seconds, in the middle of the others.
    public let wait: Double?, waits: [Share<Wait>]

    public init(_ pulls: [PullFact], scope: Scope, period: Period, now: Date, calendar: Calendar = .current) {
        let slots = Slots(period.columns(now: now, calendar: calendar))
        var columns = Array(repeating: Column(), count: slots.count)
        var times: [Double] = []
        var unmerged = 0
        for it in pulls where scope.has(repo: it.repo, isMine: it.isMine) {
            if let slot = slots[it.opened] {
                columns[slot].opened += 1
                if it.merged == nil { unmerged += 1 }
            }
            if let merged = it.merged, let slot = slots[merged] {
                columns[slot].merged += 1
                times.append(max(0, merged.timeIntervalSince(it.opened)))
            }
        }
        self.columns = columns
        self.unmerged = unmerged
        opened = columns.reduce(0) { $0 + $1.opened }
        merged = columns.reduce(0) { $0 + $1.merged }
        wait = median(times)
        let groups = Dictionary(grouping: times, by: Wait.init)
        waits = Wait.allCases.map { Share(key: $0, count: groups[$0]?.count ?? 0) }
    }
}
