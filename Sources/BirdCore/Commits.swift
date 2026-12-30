import Foundation

/// A commit that reached the main branch, or something else GitHub counts on a person's profile.
public struct Commit: Sendable, Equatable, Identifiable {
    /// Merges only join commits that were already there. They count, like the pull requests and issues someone opened,
    /// only when the person asks for GitHub's way of counting.
    public enum Kind: Sendable { case commit, merge, opened }

    public let id: String, repo: String, date: Date
    /// Nil when the commit's e-mail isn't linked to any GitHub account.
    public let who: String?
    public let kind: Kind

    public init(id: String, repo: String, who: String?, date: Date, kind: Kind = .commit) {
        self.id = id
        self.repo = repo
        self.who = who
        self.date = date
        self.kind = kind
    }
}

/// The days on the chart: today and what it can be compared with.
public enum CommitDay: CaseIterable, Sendable {
    case today, yesterday, weekBefore

    public func interval(now: Date, calendar: Calendar = .current) -> DateInterval {
        let back = self == .today ? 0 : self == .yesterday ? -1 : -7
        let day = calendar.date(byAdding: .day, value: back, to: calendar.startOfDay(for: now)) ?? now
        return calendar.dateInterval(of: .day, for: day) ?? DateInterval(start: day, duration: 86400)
    }
}

/// What the app keeps of a project's main branch.
public struct CommitHistory: Sendable, Equatable {
    /// The last commit. While it is the same, there is nothing new to read.
    public var tip: String
    public var commits: [Commit]
    /// Who has been committing lately, even if not on the days of the chart.
    public var people: Set<String>

    public init(tip: String, commits: [Commit], people: Set<String> = []) {
        self.tip = tip
        self.commits = commits
        self.people = people
    }
}

/// What the person wants to see about the commits. It is remembered as they leave it.
public struct CommitsChoice: Codable, Equatable, Sendable {
    public enum Who: String, Codable, CaseIterable, Sendable { case all, me, team }
    public enum Against: String, Codable, CaseIterable, Sendable { case yesterday, week, nothing }
    public enum Style: String, Codable, CaseIterable, Sendable { case climb, hours }

    /// More lines than this, and their names run into each other.
    public static let mateLimit = 4
    /// Stands for every project that isn't on the list, among the ones that count.
    public static let outsideID = "*"

    public var isShown = true
    /// Off at first: when it doesn't fit, macOS hides the whole icon.
    public var inBar = false
    public var who = Who.all
    public var against = Against.yesterday
    public var style = Style.climb
    /// The teammates to compare with, only the ones the person picked.
    public private(set) var mates: [String] = []
    /// The projects that count, in lower case. Empty means all of them, including the ones still to come.
    public private(set) var only: Set<String> = []
    /// Also counts what the person commits in projects that aren't on the list.
    public private(set) var outside = false
    /// Counts the person's own work as their profile on GitHub does. It doesn't change the total or the teammates.
    public var likeGitHub = false

    public init() {}

    /// The profile counts every project, on the list or not.
    public var isLikeGitHub: Bool { likeGitHub && who == .me }
    public var countsOutside: Bool { outside || isLikeGitHub }
    /// Read even while the filter shows everyone, so that changing it doesn't start the count over.
    public var readsOutside: Bool { outside || likeGitHub }

    private enum CodingKeys: String, CodingKey {
        case isShown, inBar, who, against, style, mates, only, outside, likeGitHub
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Something from another version is left at the default instead of losing the rest.
        isShown = (try? c.decode(Bool.self, forKey: .isShown)) ?? true
        inBar = (try? c.decode(Bool.self, forKey: .inBar)) ?? false
        who = (try? c.decode(Who.self, forKey: .who)) ?? .all
        against = (try? c.decode(Against.self, forKey: .against)) ?? .yesterday
        style = (try? c.decode(Style.self, forKey: .style)) ?? .climb
        mates = Array(((try? c.decode([String].self, forKey: .mates)) ?? []).prefix(Self.mateLimit))
        only = (try? c.decode(Set<String>.self, forKey: .only)) ?? []
        outside = (try? c.decode(Bool.self, forKey: .outside)) ?? false
        likeGitHub = (try? c.decode(Bool.self, forKey: .likeGitHub)) ?? false
    }

    public func has(mate: String) -> Bool { mates.contains { $0.lowercased() == mate.lowercased() } }

    public mutating func setMate(_ name: String, _ on: Bool) {
        guard on != has(mate: name) else { return }
        if !on {
            mates.removeAll { $0.lowercased() == name.lowercased() }
        } else if mates.count < Self.mateLimit {
            mates.append(name)
        }
    }

    /// Everything that can count: the projects on the list and, if wanted, the ones outside it.
    public func reach(_ follows: [Follow]) -> [String] { follows.map(\.id) + (countsOutside ? [Self.outsideID] : []) }

    /// The ones that count now. A choice made only of projects that left the list is worth nothing.
    public func counted(_ follows: [Follow]) -> Set<String> {
        let all = Set(reach(follows))
        let picked = all.intersection(only)
        return picked.isEmpty ? all : picked
    }

    /// In Settings, each project has its own switch. The last one stays on.
    public mutating func setCounting(_ id: String, _ on: Bool, of follows: [Follow]) {
        var picked = counted(follows)
        if on { picked.insert(id) } else { picked.remove(id) }
        guard !picked.isEmpty else { return }
        only = picked == Set(reach(follows)) ? [] : picked
    }

    /// In the filter, the first click leaves only that project. The next ones add to it or take from it.
    public mutating func pick(_ id: String, of follows: [Follow]) {
        let all = Set(reach(follows))
        var picked = counted(follows)
        if picked == all { picked = [id] } else if !picked.insert(id).inserted { picked.remove(id) }
        only = picked == all ? [] : picked
    }

    public mutating func pickAll() { only = [] }

    public mutating func setOutside(_ on: Bool) {
        outside = on
        if !on { only.remove(Self.outsideID) } else if !only.isEmpty { only.insert(Self.outsideID) }
    }

    /// Back to how it began. The people and projects picked aren't a preference to undo.
    public mutating func reset() {
        var new = CommitsChoice()
        new.mates = mates
        new.only = only.subtracting([Self.outsideID])
        self = new
    }
}

/// The numbers and lines of a chart, ready to be drawn.
public struct CommitsBoard: Equatable, Sendable {
    /// One line of the chart: everyone together, or one person.
    public struct Row: Equatable, Sendable, Identifiable {
        public let id: String, name: String, isMe: Bool
        /// When each commit was made, in minutes since midnight, in order.
        public let minutes: [Int]
        public func count(until minute: Int) -> Int { CommitsBoard.count(minutes, until: minute) }
        public var hours: [Int] { CommitsBoard.hours(minutes) }
    }

    /// How much one person or project did until this hour, and on the other day until the same hour.
    public struct Part: Equatable, Sendable, Identifiable {
        public let id: String, name: String, isMe: Bool, count: Int, before: Int
    }

    public let choice: CommitsChoice
    public let now: Int
    public let rows: [Row]
    /// The whole other day. Nil when nothing is compared, or when people are.
    public let past: [Int]?
    /// "ontem" or "terça passada".
    public let pastName: String
    public let pastShort: String
    /// The project of the filter's own words, or how many they are. Nil when all of them count.
    public let scope: String?
    public let people: [Part], projects: [Part]

    public init(
        histories: [String: CommitHistory], opened: [Commit] = [], choice: CommitsChoice, me: String?,
        follows: [Follow], now: Date = .now, calendar: Calendar = .current
    ) {
        self.choice = choice
        let mine = me?.lowercased()
        let counted = choice.counted(follows)
        let names = Dictionary(follows.map { ($0.id, $0.shortRepo) }, uniquingKeysWith: { a, _ in a })

        // The projects on the list go first: a fork or a renamed one has the same commits, and they count once.
        var seen = Set<String>()
        let listed = follows.compactMap { histories[$0.id] }.flatMap(\.commits)
        let outside =
            choice.countsOutside
            ? histories.filter { names[$0.key] == nil }.sorted { $0.key < $1.key }.flatMap(\.value.commits)
                .filter { mine != nil && $0.who?.lowercased() == mine } : []
        func place(_ commit: Commit) -> String {
            let id = commit.repo.lowercased()
            return names[id] == nil ? CommitsChoice.outsideID : id
        }
        let wanted =
            choice.isLikeGitHub ? listed + outside + opened : (listed + outside).filter { $0.kind == .commit }
        let all = wanted.filter { seen.insert($0.id).inserted && counted.contains(place($0)) }

        func minute(_ date: Date) -> Int {
            let parts = calendar.dateComponents([.hour, .minute], from: date)
            return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        }
        func on(_ day: CommitDay) -> [Commit] {
            let range = day.interval(now: now, calendar: calendar)
            return all.filter { range.start <= $0.date && $0.date < range.end }
        }
        let clock = minute(now)
        self.now = clock
        let today = on(.today)
        // The clock of who made the commit may be a little ahead of this one.
        func minutes(_ commits: [Commit], until end: Int = 1439) -> [Int] {
            commits.map { min(minute($0.date), end) }.sorted()
        }

        let picked = Set(choice.mates.map { $0.lowercased() })
        func belongs(_ commit: Commit) -> Bool {
            let who = commit.who?.lowercased()
            switch choice.who {
            case .all: return true
            case .me: return who != nil && who == mine
            case .team: return who != nil && (who == mine || picked.contains(who ?? ""))
            }
        }

        switch choice.who {
        case .all, .me:
            rows = [
                Row(id: "", name: "", isMe: choice.who == .me, minutes: minutes(today.filter(belongs), until: clock))
            ]
        case .team:
            func row(_ id: String, _ name: String, isMe: Bool = false) -> Row {
                let own = today.filter { $0.who?.lowercased() == id }
                return Row(id: id, name: name, isMe: isMe, minutes: minutes(own, until: clock))
            }
            let mates = choice.mates.filter { $0.lowercased() != mine }.sorted { $0.lowercased() < $1.lowercased() }
            rows = [row(mine ?? "", "você", isMe: true)] + mates.map { row($0.lowercased(), $0) }
        }

        let other: CommitDay = choice.against == .week ? .weekBefore : .yesterday
        let before = on(other)
        past = choice.who == .team || choice.against == .nothing ? nil : minutes(before.filter(belongs))
        (pastName, pastShort) =
            other == .yesterday
            ? ("ontem", "ontem")
            : Self.weekBefore(calendar.component(.weekday, from: now))

        if counted == Set(choice.reach(follows)) {
            scope = nil
        } else if counted.count == 1, let id = counted.first {
            scope = id == CommitsChoice.outsideID ? "fora da lista" : names[id].map { "em \($0)" }
        } else {
            scope = "em \(counted.count) projetos"
        }

        typealias Name = (id: String, name: String, isMe: Bool)
        func parts(_ list: [Name], _ key: (Commit) -> String) -> [Part] {
            let ours = Dictionary(grouping: today.filter(belongs), by: key)
            let theirs = Dictionary(grouping: before.filter(belongs), by: key)
            return list.map { item in
                Part(
                    id: item.id, name: item.name, isMe: item.isMe, count: ours[item.id]?.count ?? 0,
                    before: Self.count(minutes(theirs[item.id] ?? []), until: clock))
            }
        }
        let places: [Name] = choice.reach(follows).filter(counted.contains).map { id in
            (id: id, name: names[id] ?? "Fora da lista", isMe: false)
        }
        projects = parts(places, place)
        if choice.who == .team {
            people = parts(rows.map { ($0.id, $0.name, $0.isMe) }) { $0.who?.lowercased() ?? "" }
        } else if choice.who == .me {
            people = []
        } else {
            var found: [String: String] = [:]
            for commit in today + before { if let who = commit.who { found[who.lowercased()] = who } }
            if let mine { found[mine] = nil }
            var list: [Name] = found.sorted { $0.key < $1.key }.map { (id: $0.key, name: $0.value, isMe: false) }
            if let mine { list.insert((mine, "você", true), at: 0) }
            if (today + before).contains(where: { $0.who == nil }) { list.append(("", "sem conta ligada", false)) }
            people = parts(list) { $0.who?.lowercased() ?? "" }
        }
    }

    /// "3 commits", or "3 contribuições" when it counts like GitHub.
    public func words(_ count: Int) -> String { "\(count) \(noun(count))" }
    public func noun(_ count: Int) -> String {
        choice.isLikeGitHub ? (count == 1 ? "contribuição" : "contribuições") : count == 1 ? "commit" : "commits"
    }

    public var total: Int { rows.reduce(0) { $0 + $1.minutes.count } }

    /// "16 a mais que ontem a esta hora", with the projects when they aren't all there.
    public var phrase: String {
        let place = scope ?? ""
        let opening = place.isEmpty ? "" : place.prefix(1).uppercased() + place.dropFirst()
        if choice.who == .team {
            return [Words.count(rows.count, "pessoa", "pessoas"), place].filter { !$0.isEmpty }.joined(separator: " ")
        }
        guard let past else {
            guard let last = rows.first?.minutes.last else { return opening }
            let words = "último às \(Self.clock(last))"
            return opening.isEmpty ? words.prefix(1).uppercased() + words.dropFirst() : "\(opening), \(words)"
        }
        let gap = total - Self.count(past, until: now)
        let words =
            gap == 0
            ? "igual a \(pastName) a esta hora"
            : "\(abs(gap)) a \(gap > 0 ? "mais" : "menos") que \(pastName) a esta hora"
        return opening.isEmpty ? words.prefix(1).uppercased() + words.dropFirst() : "\(opening), \(words)"
    }

    public static func count(_ minutes: [Int], until minute: Int) -> Int { minutes.count { $0 <= minute } }

    public static func hours(_ minutes: [Int]) -> [Int] {
        minutes.reduce(into: Array(repeating: 0, count: 24)) { $0[min(23, $1 / 60)] += 1 }
    }

    public static func clock(_ minute: Int) -> String {
        let minute = min(1439, max(0, minute))
        return String(format: "%02d:%02d", minute / 60, minute % 60)
    }

    /// The same day of last week. In Portuguese, Saturday and Sunday are masculine. 1 is Sunday.
    public static func weekBefore(_ weekday: Int) -> (String, String) {
        let names = ["domingo", "segunda", "terça", "quarta", "quinta", "sexta", "sábado"]
        let name = names[(weekday - 1) % 7]
        return ("\(name) \(weekday == 1 || weekday == 7 ? "passado" : "passada")", name)
    }
}

extension Follow {
    public var shortRepo: String { repo.split(separator: "/").last.map(String.init) ?? repo }
}
