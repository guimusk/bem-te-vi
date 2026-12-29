import Foundation
import Observation

/// Follows what the team pushes. Reads GitHub every minute; an unchanged answer doesn't count against the limit.
@MainActor @Observable
public final class TeamMonitor {
    private struct Feed { var etag: String?, seen: Set<String>? }
    private struct State {
        var activity = Feed(), pulls = Feed()
        var error: FetchError?, failures = 0, read = false
        /// The same patience as with the runs: a single failure isn't reported.
        var broken: Bool { error != nil && (failures > 1 || !read) }
    }

    /// Newest first.
    public private(set) var events: [TeamEvent] = []
    public private(set) var me: String?
    public private(set) var lastRead: Date?
    /// What is wrong with the projects followed without their runs: about the others, `Monitor` already tells.
    public private(set) var notice: Notice?

    /// The teammates' news from a single read, oldest first.
    @ObservationIgnored public var onNews: ([TeamEvent]) -> Void = { _ in }
    /// Also counts what the person pushes themselves.
    public private(set) var includeMine: Bool
    @ObservationIgnored private let source: TeamSource
    @ObservationIgnored private var states: [String: State] = [:]
    @ObservationIgnored private var follows: [Follow]
    @ObservationIgnored private var online = true
    @ObservationIgnored private var pausedUntil = Date.distantPast
    @ObservationIgnored private var rate: RateInfo?
    /// Events with no title to show: not worth asking again.
    @ObservationIgnored private var untitled: Set<String> = []
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var sleeper: Task<Void, Never>?
    /// Something changed and it's worth reading again right away, even if a read is already under way.
    @ObservationIgnored private var hurry = false

    public init(follows: [Follow], source: TeamSource, includeMine: Bool = false) {
        self.includeMine = includeMine
        self.follows = follows
        self.source = source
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

    public func setFollows(_ new: [Follow]) {
        guard new != follows else { return }
        let old = follows
        follows = new
        for repo in states.keys {
            guard let follow = follow(repo) else {
                states[repo] = nil
                continue
            }
            // What isn't read gets old: when it comes back, the first read is silent again.
            if !Self.readsActivity(follow) { states[repo]?.activity = Feed() }
            if !follow.sees(.pulls) { states[repo]?.pulls = Feed() }
            // Something hidden is wanted now: read it again, even if it hasn't changed on GitHub.
            let before = old.first { $0.repo == repo }
            if Topic.allCases.contains(where: { follow.sees($0) && before?.sees($0) == false }) { forget(repo) }
        }
        events.removeAll { !counts($0) }
        updateNotice()
        // The list has a limited size: without one project, there is room for older news of the others.
        if old.contains(where: { follow($0.repo) == nil }) { reread() } else { refresh() }
    }

    public func setIncludeMine(_ value: Bool) {
        includeMine = value
        events.removeAll { !counts($0) }
        reread()
    }

    public func refresh() {
        hurry = true
        sleeper?.cancel()
    }

    /// Reads everything again so the list fills in now. What was seen stays seen, so none of it is announced.
    private func reread() {
        states.keys.forEach(forget)
        refresh()
    }

    private func forget(_ repo: String) {
        states[repo]?.activity.etag = nil
        states[repo]?.pulls.etag = nil
    }

    private func follow(_ repo: String) -> Follow? { follows.first { $0.repo == repo } }
    /// GitHub tells pushes and merges in the same answer.
    private static func readsActivity(_ follow: Follow) -> Bool { follow.sees(.commits) || follow.sees(.merges) }

    public func setOnline(_ value: Bool) {
        guard value != online else { return }
        online = value
        updateNotice()
        if value { refresh() }
    }

    private func turn() async -> TimeInterval {
        hurry = false
        await poll()
        return max(
            1, max(pausedUntil.timeIntervalSinceNow, Rules.isLow(rate, now: .now) ? Team.savingInterval : Team.interval)
        )
    }

    func poll(now: Date = .now) async {
        defer { updateNotice(now: now) }
        let wanted = follows.filter { Self.readsActivity($0) || $0.sees(.pulls) }.map(\.repo)
        guard online, now >= pausedUntil, !wanted.isEmpty else { return }
        if let rate, rate.remaining < Rules.reserve, rate.reset > now {
            pausedUntil = rate.reset
            return
        }
        if me == nil {
            // Without knowing who the person is, the app would sing at their own pushes: wait for the next turn.
            do { me = try await source.me() } catch {
                for repo in wanted { failed(repo, error) }
                return pause(after: error, now: now)
            }
        }
        var news: [TeamEvent] = []
        var read = false
        for repo in wanted {
            var trouble: Error?
            var answered = false
            // One request at a time, as GitHub recommends.
            for path in [\State.activity, \State.pulls] {
                guard let follow = follow(repo), now >= pausedUntil,
                    path == \State.activity ? Self.readsActivity(follow) : follow.sees(.pulls)
                else { continue }
                let feed = (states[repo] ?? State())[keyPath: path]
                do {
                    let reply =
                        try await path == \State.activity
                        ? source.activity(repo: repo, etag: feed.etag) : source.pulls(repo: repo, etag: feed.etag)
                    read = true
                    answered = true
                    if let new = reply.rate { rate = new }
                    // The person may have changed their mind during the request.
                    guard let follow = self.follow(repo),
                        path == \State.activity ? Self.readsActivity(follow) : follow.sees(.pulls),
                        let page = reply.value
                    else { continue }
                    let fresh = Team.news(seen: feed.seen, page: page, now: now)
                    states[repo, default: State()][keyPath: path] = Feed(etag: reply.etag, seen: Set(page.map(\.id)))
                    merge(page.filter(counts))
                    news += fresh.filter(announces)
                } catch {
                    trouble = error
                    pause(after: error, now: now)
                }
            }
            if let trouble { failed(repo, trouble) } else if answered { succeeded(repo) }
        }
        if read { lastRead = now }
        news = Team.digest(news)
        // A title helps, but it can't delay or block the notification: only for the last three.
        for i in news.indices.suffix(3) { news[i].title = await title(of: news[i], now: now) }
        // The settings may have changed during the read.
        news.removeAll { !announces($0) }
        if !news.isEmpty { onNews(news) }
        for event in Team.digest(events).suffix(Team.shown) { _ = await title(of: event, now: now) }
    }

    /// The titles of the whole list, newest first, for when all of it is on screen.
    public func loadTitles() async {
        for event in Team.digest(events).reversed() where event.title == nil {
            guard online, !Task.isCancelled else { return }
            _ = await title(of: event, now: .now)
        }
    }

    /// The event's title, fetched only once and kept in the list.
    private func title(of event: TeamEvent, now: Date) async -> String? {
        guard event.title == nil, let commit = event.commit, !untitled.contains(event.id) else { return event.title }
        // A new branch may point at someone else's commit: the branch name is used then.
        let author = event.kind == .branch ? event.who : nil
        guard now >= pausedUntil else { return nil }
        let title: String?
        do { title = try await source.title(repo: event.repo, commit: commit, by: author) } catch {
            pause(after: error, now: now)
            return nil
        }
        guard let title else {
            untitled.insert(event.id)
            return nil
        }
        if let i = events.firstIndex(where: { $0.id == event.id }) { events[i].title = title }
        return title
    }

    /// Every request counts toward the same limit, so any of them can ask for a pause.
    private func pause(after error: Error, now: Date) {
        guard case FetchError.rateLimited(let until) = error else { return }
        pausedUntil = max(until, now.addingTimeInterval(5))
    }

    private func failed(_ repo: String, _ error: Error) {
        let error = error as? FetchError ?? .unreachable
        // The pause for the limit has its own notice.
        if case .rateLimited = error { return }
        guard follow(repo) != nil else { return }
        states[repo, default: State()].error = error
        states[repo]?.failures += 1
    }

    private func succeeded(_ repo: String) {
        guard follow(repo) != nil else { return }
        states[repo, default: State()].error = nil
        states[repo]?.failures = 0
        states[repo]?.read = true
    }

    private func updateNotice(now: Date = .now) {
        let alone = follows.filter { !$0.sees(.runs) }
        let failing = alone.compactMap { follow in
            states[follow.repo].flatMap { $0.broken ? $0.error : nil }.map { (repo: follow.repo, error: $0) }
        }
        let new: Notice? =
            alone.isEmpty
            ? nil
            : .reading(
                failing, of: follows.count, online: online, pausedUntil: pausedUntil > now ? pausedUntil : nil,
                rate: rate, now: now)
        if new != notice { notice = new }
    }

    /// Whether it goes on the list.
    private func counts(_ event: TeamEvent) -> Bool {
        guard follow(event.repo)?.sees(event.topic) == true else { return false }
        return includeMine || event.who.lowercased() != me?.lowercased()
    }

    /// Whether it is also worth a notification.
    private func announces(_ event: TeamEvent) -> Bool {
        counts(event) && follow(event.repo)?.notifies(event.topic) == true
    }

    private func merge(_ page: [TeamEvent]) {
        let known = Set(events.map(\.id))
        let added = page.filter { !known.contains($0.id) }
        guard !added.isEmpty else { return }
        events = Array((events + added).sorted { $0.date > $1.date }.prefix(Team.keep))
    }
}
