import Foundation
import Observation

public protocol CommitsSource: Sendable {
    func me() async throws -> String
    /// The main branch's last commit in each project. One that can't be read is left out.
    func tips(_ repos: [String]) async throws -> Reply<[String: String]>
    /// The commits of those days, and who has been committing lately. One that can't be read is left out.
    func histories(_ repos: [String], days: [DateInterval]) async throws -> Reply<[String: CommitHistory]>
    /// The pull requests and issues the person opened on those days, in any project.
    func opened(by me: String, days: [DateInterval]) async throws -> Reply<[Commit]>
    /// The projects within reach that changed since then, the latest first.
    func pushed(since date: Date) async throws -> [String]
}

/// Counts the commits that reach the main branches. Every minute it asks only what the last commit of each project is,
/// all in one request, and reads the days again only where that changed.
@MainActor @Observable
public final class CommitsMonitor {
    public static let interval: TimeInterval = 60
    /// Looking for projects outside the list can wait longer.
    static let searchInterval: TimeInterval = 300
    /// How many projects go in one request.
    static let batch = 6
    static let outsideLimit = 40

    /// By project, in lower case.
    public private(set) var histories: [String: CommitHistory] = [:]
    /// The pull requests and issues the person opened. Nil until they are read, and while nothing counts them.
    public private(set) var opened: [Commit]?
    /// True when the last try to read them failed.
    public private(set) var missesOpened = false
    public private(set) var me: String?
    /// True once every project has been tried: before that, the total would be a wrong number.
    public private(set) var isReady = false
    /// The projects on the list that couldn't be read, by their short names.
    public private(set) var missing: [String] = []
    public private(set) var lastRead: Date?

    @ObservationIgnored private let source: CommitsSource
    @ObservationIgnored private var follows: [Follow]
    @ObservationIgnored private var outside: Bool
    @ObservationIgnored private var countsOpened: Bool
    @ObservationIgnored private var outsideRepos: [String] = []
    @ObservationIgnored private var searched = Date.distantPast
    @ObservationIgnored private var isOn: Bool
    @ObservationIgnored private var online = true
    @ObservationIgnored private var days: [DateInterval] = []
    @ObservationIgnored private var pausedUntil = Date.distantPast
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var sleeper: Task<Void, Never>?
    /// Something changed and it's worth reading again right away, even if a read is already under way.
    @ObservationIgnored private var hurry = false

    public init(
        follows: [Follow], source: CommitsSource, isOn: Bool = true, outside: Bool = false, opened: Bool = false
    ) {
        self.follows = follows
        self.source = source
        self.isOn = isOn
        self.outside = outside
        countsOpened = opened
    }

    public func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let wait = await self?.turn() else { return }
                let sleeper = Task { _ = try? await Task.sleep(for: .seconds(wait), tolerance: .seconds(3)) }
                self?.sleeper = sleeper
                if self?.hurry == true { sleeper.cancel() }
                await sleeper.value
            }
        }
    }

    private func turn() async -> TimeInterval {
        hurry = false
        await poll()
        return max(1, max(pausedUntil.timeIntervalSinceNow, Self.interval))
    }

    public func refresh() {
        hurry = true
        sleeper?.cancel()
    }

    public func setFollows(_ new: [Follow]) {
        guard new.map(\.id) != follows.map(\.id) else { return }
        follows = new
        // Someone just added isn't a hole in the total: it is read right away.
        if !new.allSatisfy({ histories[$0.id] != nil }) { isReady = false }
        searched = .distantPast
        trim()
        refresh()
    }

    /// Nothing is read while nothing shows it.
    public func set(isOn: Bool, outside: Bool, opened: Bool = false) {
        guard isOn != self.isOn || outside != self.outside || opened != countsOpened else { return }
        self.isOn = isOn
        countsOpened = opened
        if !opened { (self.opened, missesOpened) = (nil, false) }
        self.outside = outside
        searched = .distantPast
        if !outside { outsideRepos = [] }
        trim()
        refresh()
    }

    public func setOnline(_ value: Bool) {
        guard value != online else { return }
        online = value
        if value { refresh() }
    }

    /// Everyone who has been committing to the projects on the list, except the person, in alphabetical order.
    public var teammates: [String] {
        var names: [String: String] = [:]
        for follow in follows { for name in histories[follow.id]?.people ?? [] { names[name.lowercased()] = name } }
        if let me { names[me.lowercased()] = nil }
        return names.sorted { $0.key < $1.key }.map(\.value)
    }

    /// Right after midnight, or without internet since yesterday, what was read isn't about today.
    public func isReady(at now: Date, for choice: CommitsChoice = CommitsChoice()) -> Bool {
        guard isReady, let today = days.first, !choice.isLikeGitHub || opened != nil else { return false }
        return today.start <= now && now < today.end
    }

    private func trim() {
        let wanted = Set((follows.map(\.repo) + outsideRepos).map { $0.lowercased() })
        histories = histories.filter { wanted.contains($0.key) }
        missing.removeAll { name in !follows.contains { $0.shortRepo == name } }
    }

    func poll(now: Date = .now, calendar: Calendar = .current) async {
        guard isOn, online, now >= pausedUntil, !follows.isEmpty else { return }
        let days = CommitDay.allCases.map { $0.interval(now: now, calendar: calendar) }
        if days != self.days {
            // Midnight, or another time zone: yesterday's total isn't today's.
            self.days = days
            histories = [:]
            opened = nil
            isReady = false
            searched = .distantPast
        }
        do {
            if me == nil { me = try await source.me() }
            if outside, now.timeIntervalSince(searched) >= Self.searchInterval {
                let listed = Set(follows.map(\.id))
                let found = try await source.pushed(since: days.map(\.start).min() ?? now)
                outsideRepos = Array(found.filter { !listed.contains($0.lowercased()) }.prefix(Self.outsideLimit))
                searched = now
            }
            let repos = follows.map(\.repo) + (outside ? outsideRepos : [])
            let known = repos.filter { histories[$0.lowercased()] != nil }
            var failed = Set<String>()
            var due = repos.filter { histories[$0.lowercased()] == nil }
            if !known.isEmpty {
                let reply = try await source.tips(known)
                note(reply.rate, now: now)
                let tips = reply.value ?? [:]
                for repo in known {
                    guard let tip = tips[repo] else {
                        failed.insert(repo)
                        continue
                    }
                    if tip != histories[repo.lowercased()]?.tip { due.append(repo) }
                }
            }
            var read: [String: CommitHistory] = [:]
            // One request at a time, as GitHub recommends.
            for start in stride(from: 0, to: due.count, by: Self.batch) {
                let batch = Array(due[start..<min(start + Self.batch, due.count)])
                let reply: Reply<[String: CommitHistory]>
                do { reply = try await source.histories(batch, days: days) } catch let error as FetchError {
                    if case .rateLimited = error { throw error }
                    // The others may still answer. These get another try in the next round.
                    failed.formUnion(batch)
                    continue
                }
                note(reply.rate, now: now)
                for repo in batch {
                    if let history = reply.value?[repo] {
                        read[repo.lowercased()] = history
                    } else {
                        failed.insert(repo)
                    }
                }
            }
            var mine: [Commit]?
            if countsOpened, let me {
                do {
                    let reply = try await source.opened(by: me, days: days)
                    note(reply.rate, now: now)
                    mine = reply.value
                } catch let error as FetchError {
                    // The projects were already read: only the next round waits.
                    if case .rateLimited(let until) = error { pausedUntil = max(until, now.addingTimeInterval(5)) }
                }
            }
            // All at once: a total that climbs while it is read would look like news.
            histories.merge(read) { _, new in new }
            // They may have been turned off during the requests.
            if countsOpened {
                opened = mine ?? opened
                missesOpened = mine == nil
            }
            // The list may have changed during the requests.
            trim()
            missing = follows.filter { failed.contains($0.repo) }.map(\.shortRepo)
            // With nothing read, zero would be a claim the app can't make.
            isReady =
                !histories.isEmpty && follows.allSatisfy { histories[$0.id] != nil || failed.contains($0.repo) }
            lastRead = now
        } catch FetchError.rateLimited(let until) {
            pausedUntil = max(until, now.addingTimeInterval(5))
        } catch {
            // What was read before stays. The panel's own notice tells about the internet and the login.
        }
    }

    /// These requests have a limit of their own, apart from the one of the runs.
    private func note(_ rate: RateInfo?, now: Date) {
        if let rate, rate.remaining < Rules.reserve, rate.reset > now { pausedUntil = rate.reset }
    }
}
