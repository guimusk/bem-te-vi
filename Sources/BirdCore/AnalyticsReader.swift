import Foundation
import Observation

/// Reads what the analytics show, only while they are open and only as far back as the person looks. It stays in
/// memory while the app is open, so that the next look only reads what is new.
@MainActor @Observable
public final class AnalyticsReader {
    public enum Need: Hashable, Sendable {
        case profile
        case efforts(since: Date)
        /// One day alone, to tell where its work went.
        case day(Date)
        case runs(since: Date)
        case pulls(since: Date)
        case steps([RunFact])

        public static func == (a: Need, b: Need) -> Bool { a.key == b.key }
        public func hash(into hasher: inout Hasher) { hasher.combine(key) }
        private var key: String {
            switch self {
            case .profile: "profile"
            case .efforts(let date): "efforts \(date.timeIntervalSince1970)"
            case .day(let date): "day \(date.timeIntervalSince1970)"
            case .runs(let date): "runs \(date.timeIntervalSince1970)"
            case .pulls(let date): "pulls \(date.timeIntervalSince1970)"
            case .steps(let runs): "steps \(runs.map { "\($0.id)" })"
            }
        }
    }
    private enum Topic { case efforts, runs, pulls }

    /// How long what was read is good for.
    static let fresh: TimeInterval = 120
    /// How many stretches or projects go in one request. More than this, and GitHub gives up on it.
    static let effortBatch = 12, pullBatch = 6
    static let runsAtOnce = 3
    /// The failures whose steps are read: each one takes a request.
    public static let stepLimit = 20

    /// By the start of each day.
    public private(set) var profile: (counts: [Date: Int], before: Int)?
    public private(set) var efforts: [Effort] = []
    public private(set) var runs: [RunFact] = []
    public private(set) var pulls: [PullFact] = []
    /// Where each failed run stopped, by its id. Empty when GitHub doesn't tell.
    public private(set) var steps: [Int64: String] = [:]
    /// From 0 to 1, of what is being read now.
    public private(set) var progress = 0.0
    /// Why the last reading stopped halfway.
    public private(set) var trouble: FetchError?
    private var unread: [Topic: Set<String>] = [:]

    @ObservationIgnored private let source: AnalyticsSource
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private var repos: [String]
    @ObservationIgnored private var me: String?
    @ObservationIgnored private var profileRead = Date.distantPast

    // The main branches, in blocks of two weeks. A block that is over is never read again. Smaller than this there are
    // too many of them, and larger ones make a busy project go page after page, one request at a time.
    private static let blockDays = 14
    @ObservationIgnored private var blocks: [String: [Int: Block]] = [:]
    @ObservationIgnored private var tips: [String: String] = [:]
    @ObservationIgnored private var tipsRead = Date.distantPast
    private struct Block {
        var efforts: [Effort] = []
        let read: Date
        /// Something new arrived since. What was read stays in sight until the new reading comes.
        var isStale = false
    }

    private struct Reach {
        /// Everything between the two was read.
        var low: Date?, high: Date?
        var cursor: String?, going: Date?
    }
    @ObservationIgnored private var runsReach: [String: Reach] = [:]
    @ObservationIgnored private var runsByID: [Int64: RunFact] = [:]
    @ObservationIgnored private var pullsReach: [String: Reach] = [:]
    @ObservationIgnored private var pullsByID: [String: PullFact] = [:]

    public init(repos: [String], source: AnalyticsSource, calendar: Calendar = .current) {
        self.repos = repos
        self.source = source
        self.calendar = calendar
    }

    public func setRepos(_ new: [String]) {
        guard new != repos else { return }
        repos = new
        let kept = Set(new.map { $0.lowercased() })
        blocks = blocks.filter { kept.contains($0.key) }
        runsReach = runsReach.filter { kept.contains($0.key) }
        pullsReach = pullsReach.filter { kept.contains($0.key) }
        runsByID = runsByID.filter { kept.contains($0.value.repo) }
        pullsByID = pullsByID.filter { kept.contains($0.value.repo) }
        tipsRead = .distantPast
        gather()
        runs = Array(runsByID.values)
        pulls = Array(pullsByID.values)
    }

    // MARK: - What is known

    /// True when everything that need asks for was read, except the projects in `missing`.
    public func has(_ need: Need) -> Bool {
        switch need {
        case .profile: return profile != nil
        case .efforts(let since): return holds(blocksSince(since))
        case .day(let day): return holds(index(of: day)...index(of: day))
        case .runs(let since): return covers(runsReach, .runs, since)
        case .pulls(let since): return covers(pullsReach, .pulls, since)
        case .steps(let runs): return runs.allSatisfy { steps[$0.id] != nil }
        }
    }

    /// The projects that couldn't be read, in lower case.
    public func missing(for need: Need) -> Set<String> {
        switch need {
        case .profile, .steps: []
        case .efforts, .day: unread[.efforts] ?? []
        case .runs: unread[.runs] ?? []
        case .pulls: unread[.pulls] ?? []
        }
    }

    private func holds(_ range: ClosedRange<Int>) -> Bool {
        // Read so that a view asking about it is told when it changes.
        _ = efforts
        let failed = unread[.efforts] ?? []
        return repos.allSatisfy { repo in
            let id = repo.lowercased()
            return failed.contains(id) || range.allSatisfy { blocks[id]?[$0] != nil }
        }
    }

    private func covers(_ reach: [String: Reach], _ topic: Topic, _ since: Date) -> Bool {
        _ = (runs, pulls)
        let failed = unread[topic] ?? []
        return repos.allSatisfy { repo in
            let id = repo.lowercased()
            return failed.contains(id) || reach[id]?.low.map { $0 <= since } == true
        }
    }

    // MARK: - Reading

    /// Stops when its task is cancelled, and what was already read stays.
    public func load(_ need: Need, now: Date = .now) async {
        guard !repos.isEmpty || need == .profile else { return }
        (progress, trouble) = (0, nil)
        do {
            if me == nil { me = try await source.me() }
            guard let me else { return }
            switch need {
            case .profile: try await loadProfile(now)
            case .efforts(let since): try await loadEfforts(blocksSince(since, now: now), me, now)
            case .day(let day): try await loadEfforts(index(of: day)...index(of: day), me, now)
            case .runs(let since): try await loadRuns(since, me, now)
            case .pulls(let since): try await loadPulls(since, me, now)
            case .steps(let runs): try await loadSteps(runs)
            }
        } catch {
            guard !Task.isCancelled else { return }
            trouble = error as? FetchError ?? .unreachable
        }
    }

    private func loadProfile(_ now: Date) async throws {
        let from = YearBoard.start(now: now, calendar: calendar)
        if profile != nil, now.timeIntervalSince(profileRead) < Self.fresh,
            calendar.isDate(profileRead, inSameDayAs: now)
        {
            return
        }
        let before = calendar.date(byAdding: .day, value: -365, to: from) ?? from
        let reply = try await source.profile(from: from, before: before, to: now)
        guard let year = reply.value else { throw FetchError.badResponse }
        var counts: [Date: Int] = [:]
        for (name, count) in year.counts {
            let parts = name.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3 else { continue }
            let day = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
            if let day { counts[calendar.startOfDay(for: day)] = count }
        }
        profile = (counts, year.before)
        profileRead = now
    }

    /// The limit is shared with everything else that uses `gh`: the analytics are the first to give way.
    private func spare(_ rate: RateInfo?) throws {
        if let rate, rate.remaining < rate.limit / 5, rate.reset > .now {
            throw FetchError.rateLimited(until: rate.reset)
        }
    }

    /// Asks for many at once and, when GitHub can't take it, for fewer. What doesn't come even alone is left out.
    private func patiently<Ask: Sendable, Answer: Sendable>(
        _ asks: [Ask], _ size: inout Int, _ request: ([Ask]) async throws -> Reply<Answer>
    ) async throws -> (asked: ArraySlice<Ask>, answer: Answer?) {
        while true {
            let some = asks.prefix(size)
            do {
                let reply = try await request(Array(some))
                try Task.checkCancellation()
                try spare(reply.rate)
                return (some, reply.value)
            } catch let error as FetchError {
                try Task.checkCancellation()
                switch error {
                case .server, .badResponse, .unreachable: break
                default: throw error
                }
                if some.count == 1 {
                    // One that is out of reach isn't the network's fault, unless nothing has ever come.
                    if case .unreachable = error { throw error }
                    return (some, nil)
                }
                size = max(1, some.count / 2)
            }
        }
    }

    // MARK: Main branches

    /// A Sunday. The blocks are counted from it, so they are the same on any day.
    private var epoch: Date { calendar.date(from: DateComponents(year: 2001, month: 1, day: 7)) ?? .distantPast }

    private func index(of date: Date) -> Int {
        let days = calendar.dateComponents([.day], from: epoch, to: calendar.startOfDay(for: date)).day ?? 0
        return Int((Double(days) / Double(Self.blockDays)).rounded(.down))
    }

    private func interval(_ index: Int) -> DateInterval {
        let start = calendar.date(byAdding: .day, value: index * Self.blockDays, to: epoch) ?? epoch
        return DateInterval(start: start, end: calendar.date(byAdding: .day, value: Self.blockDays, to: start) ?? start)
    }

    private func blocksSince(_ date: Date, now: Date = .now) -> ClosedRange<Int> {
        index(of: date)...max(index(of: date), index(of: now))
    }

    private func loadEfforts(_ range: ClosedRange<Int>, _ me: String, _ now: Date) async throws {
        unread[.efforts] = []
        if now.timeIntervalSince(tipsRead) >= Self.fresh {
            let reply = try await source.tips(repos)
            try Task.checkCancellation()
            for repo in repos {
                let id = repo.lowercased()
                guard let tip = reply.value?[repo], tip != tips[id] else { continue }
                tips[id] = tip
                // What was still going on when it was read may have grown.
                for (index, block) in blocks[id] ?? [:] where block.read < interval(index).end {
                    blocks[id]?[index]?.isStale = true
                }
            }
            tipsRead = now
            try spare(reply.rate)
        }
        var due: [EffortAsk] = []
        // The newest first: they are the ones every period needs.
        for index in range.reversed() {
            for repo in repos where blocks[repo.lowercased()]?[index]?.isStale ?? true {
                due.append(EffortAsk(repo: repo, days: interval(index)))
            }
        }
        let total = due.count
        defer { gather() }
        var found: [EffortAsk: [Effort]] = [:]
        var size = Self.effortBatch
        while !due.isEmpty {
            let (asked, pages) = try await patiently(due, &size) { try await source.efforts($0, me: me) }
            due.removeFirst(asked.count)
            var more: [EffortAsk] = []
            for ask in asked {
                let id = ask.repo.lowercased()
                let whole = EffortAsk(repo: ask.repo, days: ask.days)
                guard let page = pages?[ask] else {
                    unread[.efforts, default: []].insert(id)
                    due.removeAll { $0.repo == ask.repo }
                    more.removeAll { $0.repo == ask.repo }
                    continue
                }
                found[whole, default: []] += page.efforts
                if ask.cursor == nil {
                    // Nothing between this stretch and the last commit before it.
                    due.removeAll { other in
                        guard other.repo == ask.repo, other.cursor == nil, other.days.end <= ask.days.start,
                            page.older.map({ $0 < other.days.start }) ?? true
                        else { return false }
                        blocks[id, default: [:]][index(of: other.days.start)] = Block(read: now)
                        return true
                    }
                }
                if let next = page.next {
                    more.append(EffortAsk(repo: ask.repo, days: ask.days, cursor: next))
                    continue
                }
                blocks[id, default: [:]][index(of: ask.days.start)] = Block(
                    efforts: found.removeValue(forKey: whole) ?? [], read: now)
            }
            due.insert(contentsOf: more, at: 0)
            progress = max(progress, 1 - Double(due.count) / Double(total))
        }
    }

    /// The same commit can be in two projects, when one is a copy of the other. It counts once.
    private func gather() {
        var seen = Set<String>()
        efforts = repos.flatMap { repo in
            (blocks[repo.lowercased()] ?? [:]).values.flatMap(\.efforts).filter { seen.insert($0.id).inserted }
        }
    }

    // MARK: Runs

    private struct RunsAsk: Sendable {
        let repo: String, from: Date
        var to: Date
        /// Filling in what is newer than what was already read.
        let isNews: Bool
    }

    private func loadRuns(_ since: Date, _ me: String, _ now: Date) async throws {
        unread[.runs] = []
        var due: [RunsAsk] = []
        for repo in repos {
            let reach = runsReach[repo.lowercased()] ?? Reach()
            if let high = reach.high {
                let from = min(reach.going ?? high, high)
                if now.timeIntervalSince(high) >= Self.fresh {
                    due.append(RunsAsk(repo: repo, from: from, to: now, isNews: true))
                }
                if let low = reach.low, low > since {
                    due.append(RunsAsk(repo: repo, from: since, to: low, isNews: false))
                }
            } else {
                due.append(RunsAsk(repo: repo, from: since, to: now, isNews: false))
            }
        }
        let total = due.count
        defer { runs = Array(runsByID.values) }
        var going: [String: Date] = [:]
        while !due.isEmpty {
            let some = Array(due.prefix(Self.runsAtOnce))
            due.removeFirst(some.count)
            let answers = try await withThrowingTaskGroup(of: (RunsAsk, Reply<RunFactsPage>?).self) { group in
                for ask in some {
                    group.addTask { [source] in
                        do {
                            return (ask, try await source.runFacts(repo: ask.repo, from: ask.from, to: ask.to, me: me))
                        } catch let error as FetchError {
                            switch error {
                            // The project is gone, or has no Actions.
                            case .notFound, .forbidden, .server, .badResponse: return (ask, nil)
                            default: throw error
                            }
                        }
                    }
                }
                var all: [(RunsAsk, Reply<RunFactsPage>?)] = []
                for try await one in group { all.append(one) }
                return all
            }
            try Task.checkCancellation()
            for (ask, reply) in answers {
                let id = ask.repo.lowercased()
                guard let page = reply?.value else {
                    unread[.runs, default: []].insert(id)
                    due.removeAll { $0.repo == ask.repo }
                    continue
                }
                for fact in page.facts { runsByID[fact.id] = fact }
                if let date = page.going { going[id] = min(going[id] ?? date, date) }
                if !ask.isNews {
                    runsReach[id, default: Reach()].low = page.next ?? ask.from
                    if runsReach[id]?.high == nil { runsReach[id]?.high = ask.to }
                    if let date = going[id] { runsReach[id]?.going = date }
                } else if page.next == nil {
                    runsReach[id]?.high = now
                    runsReach[id]?.going = going[id]
                }
                if let next = page.next {
                    var rest = ask
                    rest.to = next
                    due.append(rest)
                }
            }
            for (_, reply) in answers { try spare(reply?.rate) }
            progress = max(progress, 1 - Double(due.count) / Double(total))
        }
    }

    // MARK: Pull requests

    private func loadPulls(_ since: Date, _ me: String, _ now: Date) async throws {
        unread[.pulls] = []
        struct Walk: Sendable {
            var ask: PullAsk
            let until: Date, isNews: Bool
        }
        var due: [Walk] = []
        for repo in repos {
            let reach = pullsReach[repo.lowercased()] ?? Reach()
            if let high = reach.high {
                if now.timeIntervalSince(high) >= Self.fresh {
                    due.append(Walk(ask: PullAsk(repo: repo), until: high, isNews: true))
                }
                if let low = reach.low, low > since {
                    due.append(Walk(ask: PullAsk(repo: repo, cursor: reach.cursor), until: since, isNews: false))
                }
            } else {
                due.append(Walk(ask: PullAsk(repo: repo), until: since, isNews: false))
            }
        }
        let total = due.count
        defer { pulls = Array(pullsByID.values) }
        var size = Self.pullBatch
        while !due.isEmpty {
            let (asked, pages) = try await patiently(due, &size) { walks in
                try await source.pullFacts(walks.map(\.ask), me: me)
            }
            due.removeFirst(asked.count)
            for walk in asked {
                let id = walk.ask.repo.lowercased()
                guard let page = pages?[walk.ask] else {
                    unread[.pulls, default: []].insert(id)
                    due.removeAll { $0.ask.repo == walk.ask.repo }
                    continue
                }
                for pull in page.pulls { pullsByID[pull.id] = pull }
                let isOver = page.next == nil || page.oldest.map { $0 < walk.until } ?? true
                if !walk.isNews {
                    // Without another page, the project has nothing older at all.
                    pullsReach[id, default: Reach()].low = page.next == nil ? .distantPast : page.oldest
                    pullsReach[id]?.cursor = page.next
                    if pullsReach[id]?.high == nil { pullsReach[id]?.high = now }
                } else if isOver {
                    pullsReach[id]?.high = now
                }
                if !isOver {
                    var rest = walk
                    rest.ask.cursor = page.next
                    due.append(rest)
                }
            }
            progress = max(progress, 1 - Double(due.count) / Double(total))
        }
    }

    // MARK: Failed steps

    private func loadSteps(_ failures: [RunFact]) async throws {
        let due = failures.prefix(Self.stepLimit).filter { steps[$0.id] == nil }
        for (i, run) in due.enumerated() {
            let repo = repos.first { $0.lowercased() == run.repo } ?? run.repo
            do {
                let reply = try await source.progress(repo: repo, id: run.id)
                let job = reply.value?.jobs.first { $0.isFinished && $0.outcome == .failure }
                steps[run.id] = job.map { $0.step ?? $0.name } ?? ""
                try spare(reply.rate)
            } catch let error as FetchError {
                guard !Task.isCancelled else { return }
                switch error {
                case .notFound, .forbidden, .server, .badResponse: steps[run.id] = ""
                default: throw error
                }
            }
            progress = Double(i + 1) / Double(due.count)
        }
    }
}
