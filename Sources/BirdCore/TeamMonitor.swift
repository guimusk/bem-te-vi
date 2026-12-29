import Foundation
import Observation

/// Follows what the team pushes. Reads GitHub every minute; an unchanged answer doesn't count against the limit.
@MainActor @Observable
public final class TeamMonitor {
    private struct Feed { var etag: String?, seen: Set<String>? }
    private struct State { var activity = Feed(), pulls = Feed() }

    /// Newest first.
    public private(set) var events: [TeamEvent] = []
    public private(set) var me: String?
    public private(set) var lastRead: Date?

    /// The teammates' news from a single read, oldest first.
    @ObservationIgnored public var onNews: ([TeamEvent]) -> Void = { _ in }
    /// Also counts what the person pushes themselves.
    public private(set) var includeMine: Bool
    @ObservationIgnored private let source: TeamSource
    @ObservationIgnored private var states: [String: State] = [:]
    @ObservationIgnored private var repos: [String]
    @ObservationIgnored private var online = true
    @ObservationIgnored private var pausedUntil = Date.distantPast
    @ObservationIgnored private var rate: RateInfo?
    /// Events with no title to show: not worth asking again.
    @ObservationIgnored private var untitled: Set<String> = []
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var sleeper: Task<Void, Never>?
    /// Something changed and it's worth reading again right away, even if a read is already under way.
    @ObservationIgnored private var hurry = false

    public init(repos: [String], source: TeamSource, includeMine: Bool = false) {
        self.includeMine = includeMine
        self.repos = repos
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

    public func setRepos(_ new: [String]) {
        repos = new
        states = states.filter { new.contains($0.key) }
        events.removeAll { !new.contains($0.repo) }
        reread()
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
        for repo in states.keys {
            states[repo]?.activity.etag = nil
            states[repo]?.pulls.etag = nil
        }
        refresh()
    }

    public func setOnline(_ value: Bool) {
        guard value != online else { return }
        online = value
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
        guard online, now >= pausedUntil, !repos.isEmpty else { return }
        if let rate, rate.remaining < Rules.reserve, rate.reset > now {
            pausedUntil = rate.reset
            return
        }
        if me == nil {
            // Without knowing who the person is, the app would sing at their own pushes: wait for the next turn.
            do { me = try await source.me() } catch { return pause(after: error, now: now) }
        }
        var news: [TeamEvent] = []
        var read = false
        for repo in repos {
            // One request at a time, as GitHub recommends.
            for path in [\State.activity, \State.pulls] {
                guard repos.contains(repo), now >= pausedUntil else { continue }
                let feed = (states[repo] ?? State())[keyPath: path]
                do {
                    let reply =
                        try await path == \State.activity
                        ? source.activity(repo: repo, etag: feed.etag) : source.pulls(repo: repo, etag: feed.etag)
                    read = true
                    if let new = reply.rate { rate = new }
                    // The repository may have been removed from the list during the request.
                    guard repos.contains(repo), let page = reply.value else { continue }
                    let fresh = Team.news(seen: feed.seen, page: page, now: now)
                    states[repo, default: State()][keyPath: path] = Feed(etag: reply.etag, seen: Set(page.map(\.id)))
                    merge(page.filter(counts))
                    news += fresh.filter(counts)
                } catch {
                    // Nothing else to do: the CI panel already shows the read problem.
                    pause(after: error, now: now)
                }
            }
        }
        if read { lastRead = now }
        news = Team.digest(news)
        // A title helps, but it can't delay or block the notification: only for the last three.
        for i in news.indices.suffix(3) { news[i].title = await title(of: news[i], now: now) }
        // The settings may have changed during the read.
        news.removeAll { !repos.contains($0.repo) || !counts($0) }
        if !news.isEmpty { onNews(news) }
        for event in Team.digest(events).suffix(Team.shown) { _ = await title(of: event, now: now) }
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

    private func counts(_ event: TeamEvent) -> Bool { includeMine || event.who.lowercased() != me?.lowercased() }

    private func merge(_ page: [TeamEvent]) {
        let known = Set(events.map(\.id))
        let added = page.filter { !known.contains($0.id) }
        guard !added.isEmpty else { return }
        events = Array((events + added).sorted { $0.date > $1.date }.prefix(Team.keep))
    }
}
