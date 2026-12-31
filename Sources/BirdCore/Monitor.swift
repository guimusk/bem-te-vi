import Foundation
import Observation

@MainActor @Observable
public final class Monitor {
    struct RepoState {
        var actions: [Run]?
        var pipelines = Pipelines()
        var runs: [Run] { (actions ?? []) + pipelines.runs }
        var etag: String?
        var lastRead: Date?
        var failures = 0
        var error: FetchError?
        var due = Date.distantPast
        /// A single failure isn't reported; two in a row, or never having read, are.
        var broken: Bool { error != nil && (failures > 1 || lastRead == nil) }
    }

    public private(set) var repos: [String]
    /// Each answer changes something here, even "nothing new". The interface must not follow it: see `publish`.
    @ObservationIgnored private(set) var states: [String: RepoState] = [:]
    /// Machine and step of each run, by its id.
    public private(set) var progress: [String: RunProgress] = [:]
    public private(set) var rate: RateInfo?
    @ObservationIgnored public private(set) var pausedUntil: Date?
    public private(set) var online = true

    @ObservationIgnored public var onChange: (Change) -> Void = { _ in }
    @ObservationIgnored private let source: RunsSource
    /// The status each run had when its jobs were last read.
    @ObservationIgnored private var progressStage: [String: String] = [:]
    @ObservationIgnored private var sleeper: Task<Void, Never>?
    @ObservationIgnored private var loop: Task<Void, Never>?

    public init(repos: [String], source: RunsSource) {
        self.repos = repos
        self.source = source
        publish()
    }

    // MARK: - What the interface shows

    public private(set) var active: [Run] = []
    public private(set) var finished: [Run] = []
    public private(set) var loaded = false
    /// The oldest read among the repositories: that's how far the whole can be trusted.
    public private(set) var lastRead: Date?
    public private(set) var notice: Notice?
    /// Some repository can't be read.
    private var isPartial = false

    public var busyCount: Int { active.count(where: \.isBusy) }
    public var currentStep: String? { active.first(where: \.isRunning).flatMap { progress[$0.id]?.step } }

    public var icon: BarIcon {
        Rules.icon(
            loaded: loaded, busy: busyCount, lastFailed: finished.first?.outcome == .failure,
            notice: notice, partial: isPartial)
    }

    private var all: [Run] { repos.flatMap { states[$0]?.runs ?? [] } }

    /// Tells the interface what changed, and only that. With dozens of repositories an answer arrives several times a
    /// second, almost always with nothing new, and each notice draws the whole panel again.
    private func publish() {
        func set<Value: Equatable>(_ path: ReferenceWritableKeyPath<Monitor, Value>, _ new: Value) {
            if self[keyPath: path] != new { self[keyPath: path] = new }
        }
        let all = all
        set(\.active, all.filter { !$0.isFinished }.sorted { $0.startedAt > $1.startedAt })
        set(
            \.finished,
            all.filter { $0.isFinished && $0.conclusion != "skipped" }.sorted { $0.updatedAt > $1.updatedAt })
        set(\.loaded, repos.allSatisfy { states[$0]?.lastRead != nil || states[$0]?.error != nil })
        set(\.lastRead, repos.compactMap { states[$0]?.lastRead }.min())
        let broken = repos.filter { states[$0]?.broken == true }
        set(\.isPartial, !broken.isEmpty)
        set(\.notice, trouble(in: broken))
    }

    private func trouble(in broken: [String]) -> Notice? {
        if repos.isEmpty {
            return Notice(
                symbol: "tray", title: "Nenhum repositório na lista", detail: "Adicione um nos ajustes.", blind: true)
        }
        let failing = broken.compactMap { repo in states[repo]?.error.map { (repo: repo, error: $0) } }
        return .reading(failing, of: repos.count, online: online, pausedUntil: pausedUntil, rate: rate)
    }

    // MARK: - Commands

    public func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled, let self { await self.step() }
        }
    }

    public func refresh() {
        for repo in repos { states[repo]?.due = .distantPast }
        sleeper?.cancel()
    }

    public func setRepos(_ new: [String]) {
        guard new != repos else { return }
        repos = new
        states = states.filter { new.contains($0.key) }
        publish()
        sleeper?.cancel()
    }

    public func setOnline(_ value: Bool) {
        guard value != online else { return }
        online = value
        publish()
        if value { refresh() }
    }

    // MARK: - Requests

    private func step() async {
        await poll()
        let wait = max(1, nextDue.timeIntervalSinceNow)
        let sleeper = Task { _ = try? await Task.sleep(for: .seconds(wait), tolerance: .seconds(1)) }
        self.sleeper = sleeper
        await sleeper.value
    }

    private var nextDue: Date {
        if let pausedUntil { return pausedUntil }
        // Offline, the connection coming back wakes the loop; the long wait is only a safety net.
        if !online || repos.isEmpty { return .now.addingTimeInterval(300) }
        return repos.map { states[$0]?.due ?? .distantPast }.min() ?? .now
    }

    func poll(now: Date = .now) async {
        defer { publish() }
        if let pausedUntil, pausedUntil <= now {
            self.pausedUntil = nil
            rate = nil
        }
        guard online, pausedUntil == nil else { return }
        // Repositories due in the next seconds go along, to wake the Mac less often.
        let due = repos.filter { (states[$0]?.due ?? .distantPast) <= now.addingTimeInterval(2) }
        let source = source
        await withTaskGroup(of: (String, Result<Reply<[Run]>, FetchError>).self) { group in
            for repo in due {
                let etag = states[repo]?.etag
                group.addTask {
                    do { return (repo, .success(try await source.runs(repo: repo, etag: etag))) } catch {
                        return (repo, .failure(error as? FetchError ?? .unreachable))
                    }
                }
            }
            for await (repo, result) in group { await apply(result, to: repo, now: now) }
        }
        publish()
        await readPipelines(of: due, now: now)
        if pausedUntil == nil, let rate, rate.remaining < Rules.reserve, rate.reset > now {
            pausedUntil = rate.reset.addingTimeInterval(2)
        }
        await readProgress(of: due, now: now)
    }

    private func apply(_ result: Result<Reply<[Run]>, FetchError>, to repo: String, now: Date) async {
        guard repos.contains(repo) else { return }
        var state = states[repo] ?? RepoState()
        switch result {
        case .success(let reply):
            note(reply.rate)
            if let page = reply.value {
                let extra = await missing(from: page, in: state.actions, repo: repo, now: now)
                // The repository may have been removed from the list during that request.
                guard repos.contains(repo) else { return }
                let runs = page + extra
                let changes = Rules.changes(from: state.actions, lastRead: state.lastRead, to: runs, now: now)
                state.actions = runs
                // With a run outside the page, the page's "nothing changed" would hide that run's end.
                state.etag = extra.contains { !$0.isFinished } ? nil : reply.etag
                changes.forEach(onChange)
            }
            state.lastRead = now
            state.error = nil
            state.failures = 0
        case .failure(let error):
            if case .rateLimited(let until) = error {
                pause(until: until, now: now)
            } else {
                state.error = error
                state.failures += 1
            }
        }
        let normal = Rules.interval(busy: state.runs.contains(where: \.isBusy), rate: rate, now: now)
        // A lasting error waits longer each time, up to 5 minutes.
        let wait = state.failures > 2 ? min(300, normal * Double(state.failures)) : normal
        state.due = now.addingTimeInterval(wait)
        states[repo] = state
        // Without news, the end of the round tells the time of the read.
        if case .success(let reply) = result, reply.value == nil { return }
        publish()
    }

    /// A run that was still going and left the first page is fetched on its own, so it neither vanishes nor gets stuck.
    private func missing(from page: [Run], in old: [Run]?, repo: String, now: Date) async -> [Run] {
        let present = Set(page.map(\.runID))
        var found: [Run] = []
        for run in old ?? [] where !run.isFinished && !present.contains(run.runID) {
            guard pausedUntil == nil else {
                found.append(run)
                continue
            }
            do {
                let reply = try await source.run(repo: repo, id: run.runID)
                note(reply.rate)
                if let value = reply.value { found.append(value) }
            } catch FetchError.notFound {
                continue  // deleted on GitHub
            } catch FetchError.rateLimited(let until) {
                pause(until: until, now: now)
                found.append(run)
            } catch {
                found.append(run)
            }
        }
        return found
    }

    /// The runs of Woodpecker, from the status of the commits. A failure here is not reported: the same server has just
    /// answered, or not, about GitHub Actions.
    private func readPipelines(of due: [String], now: Date) async {
        for repo in due {
            // One request at a time, as GitHub recommends.
            guard pausedUntil == nil, states[repo]?.error == nil, var known = states[repo]?.pipelines else { continue }
            var changes: [Change] = []
            do {
                let reply = try await source.heads(repo: repo, etag: known.etag)
                note(reply.rate)
                if let heads = reply.value { (known.heads, known.etag) = (heads, reply.etag) }
                for head in known.due(now: now) {
                    let old = known.commits[head.commit]
                    let reply = try await source.statuses(repo: repo, commit: head.commit, etag: old?.etag)
                    note(reply.rate)
                    var commit = old ?? Pipelines.Commit(head: head, etag: nil, title: nil, lastRead: now)
                    if let rows = reply.value {
                        func runs() -> [Run] {
                            Woodpecker.runs(rows, of: head, repo: repo, title: commit.title)
                        }
                        commit.runs = runs()
                        if commit.title == nil, !commit.runs.isEmpty {
                            // It helps, but nothing depends on it.
                            commit.title = try? await source.title(repo: repo, commit: head.commit, by: nil)
                            commit.runs = runs()
                        }
                        commit.etag = reply.etag
                        commit.runs.removeAll { Woodpecker.isLost($0, now: now) }
                        // A commit that has just arrived had no runs before.
                        changes += Rules.changes(
                            from: old?.runs ?? (known.lastRead == nil ? nil : []),
                            lastRead: old?.lastRead ?? known.lastRead, to: commit.runs, now: now)
                    }
                    commit.runs.removeAll { Woodpecker.isLost($0, now: now) }
                    commit.lastRead = now
                    known.commits[head.commit] = commit
                }
                known.lastRead = now
            } catch FetchError.rateLimited(let until) {
                pause(until: until, now: now)
            } catch {}
            known.trim()
            // The repository may have been removed from the list during the requests.
            guard repos.contains(repo), states[repo] != nil else { continue }
            let isNew = known.runs != states[repo]?.pipelines.runs
            states[repo]?.pipelines = known
            if isNew { publish() }
            if known.runs.contains(where: \.isBusy), let next = states[repo]?.due {
                states[repo]?.due = min(next, now.addingTimeInterval(Rules.interval(busy: true, rate: rate, now: now)))
            }
            changes.forEach(onChange)
        }
    }

    /// Running runs have their steps read along with their repository.
    /// The others, only when their status changes: enough to know the machine.
    private func readProgress(of due: [String], now: Date) async {
        let ids = Set(all.map(\.id))
        if !progress.keys.allSatisfy(ids.contains) { progress = progress.filter { ids.contains($0.key) } }
        progressStage = progressStage.filter { ids.contains($0.key) }
        guard pausedUntil == nil else { return }
        // Woodpecker tells GitHub nothing about its steps.
        let active = active.filter { $0.host == .github }
        let finished = finished.filter { $0.host == .github }
        let live = active.prefix(Self.activeLimit).filter { $0.isRunning && due.contains($0.repo) }
        let changed = (active + finished.prefix(Self.recentLimit)).filter { progressStage[$0.id] != $0.status }
        let source = source
        await withTaskGroup(of: (Run, Result<Reply<RunProgress>, FetchError>).self) { group in
            for run in changed + live.filter({ progressStage[$0.id] == $0.status }) {
                group.addTask {
                    do { return (run, .success(try await source.progress(repo: run.repo, id: run.runID))) } catch {
                        return (run, .failure(error as? FetchError ?? .unreachable))
                    }
                }
            }
            for await (run, result) in group {
                if case .failure(.rateLimited(let until)) = result {
                    pause(until: until, now: now)
                    continue
                }
                let reply = try? result.get()
                note(reply?.rate)
                let known = reply?.value?.machines.isEmpty == false
                if known, var value = reply?.value {
                    value.reached = progress[run.id]?.fraction ?? 0
                    if progress[run.id] != value { progress[run.id] = value }
                }
                // A finished run no longer changes: one try is enough, answered or not.
                if known || run.isFinished { progressStage[run.id] = run.status }
            }
        }
    }

    /// How many active runs the panel lists. All of them have their steps kept up to date.
    public static let activeLimit = 6
    public static let recentLimit = 8

    private func pause(until: Date, now: Date) {
        pausedUntil = max(until, now.addingTimeInterval(5))
        publish()
    }

    /// Answers arrive out of order: within the same window, the smallest remainder counts.
    private func note(_ new: RateInfo?) {
        guard let new else { return }
        if let rate, abs(rate.reset.timeIntervalSince(new.reset)) < 5, rate.remaining <= new.remaining { return }
        if rate != new { rate = new }
    }
}
