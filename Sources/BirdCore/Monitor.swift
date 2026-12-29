import Foundation
import Observation

@MainActor @Observable
public final class Monitor {
    struct RepoState {
        var runs: [Run]?
        var etag: String?
        var lastRead: Date?
        var failures = 0
        var error: FetchError?
        var due = Date.distantPast
        /// A single failure isn't reported; two in a row, or never having read, are.
        var broken: Bool { error != nil && (failures > 1 || lastRead == nil) }
    }

    public private(set) var repos: [String]
    private(set) var states: [String: RepoState] = [:]
    /// Machine and step of each run, by its id.
    public private(set) var progress: [String: RunProgress] = [:]
    public private(set) var rate: RateInfo?
    public private(set) var pausedUntil: Date?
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
    }

    // MARK: - What the interface shows

    private var all: [Run] { repos.flatMap { states[$0]?.runs ?? [] } }
    public var active: [Run] { all.filter { !$0.isFinished }.sorted { $0.startedAt > $1.startedAt } }
    public var finished: [Run] {
        all.filter { $0.isFinished && $0.conclusion != "skipped" }.sorted { $0.updatedAt > $1.updatedAt }
    }
    public var busyCount: Int { active.count(where: \.isBusy) }
    public var currentStep: String? { active.first(where: \.isRunning).flatMap { progress[$0.id]?.step } }
    public var loaded: Bool { repos.allSatisfy { states[$0]?.lastRead != nil || states[$0]?.error != nil } }
    /// The oldest read among the repositories: that's how far the whole can be trusted.
    public var lastRead: Date? { repos.compactMap { states[$0]?.lastRead }.min() }
    private var broken: [String] { repos.filter { states[$0]?.broken == true } }

    public var icon: BarIcon {
        Rules.icon(
            loaded: loaded, busy: busyCount, lastFailed: finished.first?.outcome == .failure,
            notice: notice, partial: !broken.isEmpty)
    }

    public var notice: Notice? {
        if repos.isEmpty {
            return Notice(
                symbol: "tray", title: "Nenhum repositório na lista", detail: "Adicione um nos ajustes.", blind: true)
        }
        if !online {
            return Notice(
                symbol: "wifi.slash", title: "Sem internet", detail: "Não dá para saber o que está rodando agora.",
                blind: true)
        }
        if let pausedUntil {
            return Notice(
                symbol: "hourglass", title: "Limite de consultas do GitHub no fim",
                detail: "Volto a consultar às \(Words.clock(pausedUntil)).", blind: true)
        }
        let errors = broken.compactMap { states[$0]?.error }
        if errors.contains(.ghMissing) {
            return Notice(
                symbol: "terminal", title: "Não achei o gh neste Mac",
                detail: "Instale o gh e entre na sua conta do GitHub.", blind: true)
        }
        if errors.contains(.ghLoggedOut) || errors.contains(.unauthorized) {
            return Notice(
                symbol: "person.crop.circle.badge.exclamationmark", title: "O gh está sem login",
                detail: "No Terminal, rode: gh auth login", blind: true)
        }
        if !errors.isEmpty, errors.count == repos.count {
            let offline = errors.allSatisfy { $0 == .offline }
            return Notice(
                symbol: offline ? "wifi.slash" : "exclamationmark.icloud",
                title: offline ? "Sem internet" : "O GitHub não respondeu",
                detail: "Não dá para saber o que está rodando agora.", blind: true)
        }
        if !broken.isEmpty {
            let names = broken.map { $0.split(separator: "/").last.map(String.init) ?? $0 }.joined(separator: ", ")
            let access = errors.allSatisfy { $0 == .notFound || $0 == .forbidden }
            return Notice(
                symbol: "exclamationmark.triangle", title: "Não consegui ler: \(names)",
                detail: access ? "Confira o nome e se a sua conta tem acesso." : "Tento de novo sozinho.", blind: false)
        }
        if let rate, Rules.isLow(rate, now: .now) {
            return Notice(
                symbol: "gauge.with.dots.needle.0percent", title: "Limite do GitHub quase no fim",
                detail: "Restam \(rate.remaining) consultas até \(Words.clock(rate.reset)). Consultando a cada 2 min.",
                blind: false)
        }
        return nil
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
        repos = new
        states = states.filter { new.contains($0.key) }
        sleeper?.cancel()
    }

    public func setOnline(_ value: Bool) {
        guard value != online else { return }
        online = value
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
                let extra = await missing(from: page, in: state.runs, repo: repo, now: now)
                // The repository may have been removed from the list during that request.
                guard repos.contains(repo) else { return }
                let runs = page + extra
                let changes = Rules.changes(from: state.runs, lastRead: state.lastRead, to: runs, now: now)
                state.runs = runs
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
        let busy = state.runs?.contains(where: \.isBusy) == true
        let normal = Rules.interval(busy: busy, rate: rate, now: now)
        // A lasting error waits longer each time, up to 5 minutes.
        let wait = state.failures > 2 ? min(300, normal * Double(state.failures)) : normal
        state.due = now.addingTimeInterval(wait)
        states[repo] = state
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

    /// Running runs have their steps read along with their repository.
    /// The others, only when their status changes: enough to know the machine.
    private func readProgress(of due: [String], now: Date) async {
        let ids = Set(all.map(\.id))
        progress = progress.filter { ids.contains($0.key) }
        progressStage = progressStage.filter { ids.contains($0.key) }
        guard pausedUntil == nil else { return }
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
                    progress[run.id] = value
                }
                // A finished run no longer changes: one try is enough, answered or not.
                if known || run.isFinished { progressStage[run.id] = run.status }
            }
        }
    }

    /// How many active runs the panel lists. All of them have their steps kept up to date.
    public static let activeLimit = 6
    public static let recentLimit = 8

    private func pause(until: Date, now: Date) { pausedUntil = max(until, now.addingTimeInterval(5)) }

    /// Answers arrive out of order: within the same window, the smallest remainder counts.
    private func note(_ new: RateInfo?) {
        guard let new else { return }
        if let rate, abs(rate.reset.timeIntervalSince(new.reset)) < 5, rate.remaining <= new.remaining { return }
        rate = new
    }
}
