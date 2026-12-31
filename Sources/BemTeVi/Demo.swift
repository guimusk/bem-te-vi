#if DEBUG
import BirdCore
import BirdKit
import SwiftUI

/// Made-up situations to see the interface without depending on real CI. CONTRIBUTING.md lists the scenes:
/// `open -n "dist/Bem-te-vi (debug).app" --args -demo running`
struct DemoSource: RunsSource, TeamSource, CatalogSource, DetailsSource, CommitsSource, AnalyticsSource {
    static var follows: [Follow] {
        var docs = Follow("aurora/aurora-docs")
        docs[.commits] = .shown
        docs[.runs] = .hidden
        return [Follow("aurora/aurora-web"), Follow("aurora/aurora-api"), docs]
    }
    let scene: String
    let started = Date.now

    init(scene: String) { self.scene = scene }

    func runs(repo: String, etag: String?) async throws -> Reply<[Run]> {
        let reset = Date.now.addingTimeInterval(1500)
        switch scene {
        case "offline": throw FetchError.offline
        case "login": throw FetchError.ghLoggedOut
        case "limit": throw FetchError.rateLimited(until: reset)
        case "partial" where repo.hasSuffix("aurora-docs"): throw FetchError.notFound
        default: break
        }
        let rate = RateInfo(limit: 5000, remaining: scene == "low" ? 312 : 3800, reset: reset)
        func run(
            _ id: Int64, _ branch: String, _ status: String, _ conclusion: String?, start: Double, end: Double = 0
        ) -> Run {
            Run(
                runID: id, repo: repo, workflow: "pr-checks", branch: branch, status: status,
                conclusion: conclusion,
                startedAt: .now.addingTimeInterval(-start), updatedAt: .now.addingTimeInterval(-end),
                url: URL(string: "https://github.com/\(repo)/actions/runs/\(id)")!,
                title: "Carrinho lembra os itens ao voltar", who: "gabriel", event: "pull_request")
        }
        var runs: [Run] = []
        if repo.hasSuffix("aurora-web") {
            runs = [
                run(1, "feat/exemplo", "completed", scene == "failed" ? "failure" : "success", start: 400, end: 90),
                run(
                    2, "docs/exemplo-de-nome-de-branch-bem-comprido-para-testar", "completed", "cancelled",
                    start: 5000, end: 4900),
            ]
            // "finishing": the run ends 10 s after opening, to see the result on the icon.
            let ended = scene == "finishing" && Date.now.timeIntervalSince(started) > 10
            if ended { runs.insert(run(3, "fix/exemplo", "completed", "success", start: 134), at: 0) }
            if scene == "running" || scene == "finishing" && !ended {
                runs.insert(run(3, "fix/exemplo", "in_progress", nil, start: 134), at: 0)
            }
        }
        if repo.hasSuffix("aurora-api") {
            runs = [run(4, "main", "completed", "failure", start: 9000, end: 8700)]
            if scene == "running" { runs.insert(run(5, "feat/outro-exemplo", "queued", nil, start: 8), at: 0) }
        }
        return Reply(value: runs, rate: rate)
    }

    /// "woodpecker": one of the projects has its runs there.
    func heads(repo: String, etag: String?) async throws -> Reply<[Head]> {
        guard scene == "woodpecker", repo.hasSuffix("aurora-api") else { return Reply(value: []) }
        return Reply(value: [
            Head(branch: "feat/frete-por-cep", commit: "c1", who: "lia", date: started.addingTimeInterval(-80)),
            Head(branch: "main", commit: "c2", who: "joao", date: started.addingTimeInterval(-900)),
        ])
    }

    func statuses(repo: String, commit: String, etag: String?) async throws -> Reply<[CommitStatus]> {
        func row(_ id: Int64, _ name: String, _ state: String, _ words: String, _ ago: Double) -> CommitStatus {
            CommitStatus(
                id: id, context: "ci/woodpecker/\(name)", state: state, description: "Pipeline \(words)",
                link: "https://ci.example.com/repos/4/pipeline/\(commit == "c1" ? 32 : 31)/\(id / 10)",
                createdAt: started.addingTimeInterval(-ago))
        }
        return Reply(
            value: commit == "c1"
                ? [
                    row(10, "pr/check", "pending", "is running", 74), row(20, "pr/imagem", "pending", "is pending", 74),
                ]
                : [
                    row(10, "push/check", "pending", "is running", 890),
                    row(11, "push/check", "success", "was successful", 700),
                    row(20, "push/imagem", "pending", "is running", 700),
                    row(21, "push/imagem", "failure", "failed", 640),
                ])
    }

    func run(repo: String, id: Int64) async throws -> Reply<Run> { throw FetchError.notFound }
    func progress(repo: String, id: Int64) async throws -> Reply<RunProgress> {
        func job(_ name: String, _ status: String, _ result: String?, _ took: Double, _ step: String? = nil) -> Job {
            Job(
                name: name, status: status, conclusion: result, startedAt: .now.addingTimeInterval(-took),
                completedAt: status == "completed" ? .now : nil, step: step)
        }
        let live = id == 3 && scene == "running"
        if id > 100 {
            // One of the made-up failures of the analytics.
            let names = ["Testes do login", "Testes do login", "Tipos", "Testes do carrinho", "Build"]
            let failure = Job(name: "check", status: "completed", conclusion: "failure", step: names[Int(id % 5)])
            return Reply(value: RunProgress(machines: [], jobs: [failure]))
        }
        let failed = id == 4 || id == 1 && scene == "failed"
        let jobs =
            id == 5
            ? []
            : [
                job("Formato e tipos", "completed", "success", 48),
                live
                    ? job("Testes", "in_progress", nil, 86, "Tests")
                    : job(
                        "Testes", "completed", failed ? "failure" : "success", 212, failed ? "Testes do login" : nil),
                live ? job("Publicar prévia", "queued", nil, 0) : job("Publicar prévia", "completed", "skipped", 0),
            ]
        return Reply(
            value: RunProgress(
                machines: ["ubuntu-latest"], step: id == 3 ? "Tests" : nil, done: 8, total: 13, jobs: jobs))
    }
}

extension DemoSource {
    func projects(page: Int) async throws -> Reply<[Project]> {
        switch scene {
        case "offline": throw FetchError.offline
        case "login": throw FetchError.ghLoggedOut
        default: break
        }
        let names: [(String, Double)] = [
            ("aurora/aurora-web", 0.3), ("aurora/aurora-api", 1.2), ("voce/receitas", 5), ("aurora/aurora-docs", 26),
            ("aurora/aurora-mobile", 30), ("farol/mapa-de-trilhas", 49), ("aurora/design-system", 75),
            ("voce/dotfiles", 200), ("farol/previsao-do-tempo", 400), ("aurora/infraestrutura", 900),
            ("aurora/site-institucional", 2400), ("voce/exercicios-de-swift", 9000), ("farol/arquivo-de-fotos", 20000),
        ]
        return Reply(
            value: names.map { name, hours in
                Project(
                    name: name, isPrivate: !name.hasPrefix("farol"), pushedAt: .now.addingTimeInterval(-hours * 3600))
            })
    }
    func project(_ name: String) async throws -> Project {
        if name.hasSuffix("nao-existe") { throw FetchError.notFound }
        return Project(name: name)
    }
}

extension DemoSource {
    func details(of event: TeamEvent) async throws -> EventDetails {
        if scene == "offline" { throw FetchError.offline }
        var all = EventDetails()
        all.text =
            "Quem fecha a página e volta mais tarde encontra o carrinho como deixou.\n\n• Guarda os itens por 30 dias\n• Avisa se um preço mudou"
        if UserDefaults.standard.bool(forKey: "english") {
            all.text =
                "Someone who closes the page and comes back later finds the cart as they left it.\n\n• Keeps the items for 30 days\n• Warns when a price has changed"
        }
        if event.kind == .pullRequest {
            all.pull = .open
            all.into = "main"
            (all.commitCount, all.fileCount, all.added, all.removed) = (3, 7, 184, 42)
            return all
        }
        all.commits = [
            .init(title: event.title ?? "", who: event.who),
            .init(title: "Guarda os itens no navegador", who: event.who),
            .init(title: "Testes do carrinho vazio", who: "lia"),
        ]
        all.commitCount = 3
        all.files = [
            .init(name: "src/carrinho/guardar.ts", added: 96, removed: 4),
            .init(name: "src/carrinho/componentes/lista-de-itens-do-carrinho.tsx", added: 38, removed: 21),
            .init(name: "tests/carrinho.test.ts", added: 57, removed: 0),
        ]
        (all.fileCount, all.added, all.removed) = (3, 191, 25)
        return all
    }
}

/// Made-up people and projects. In the "sing" scene, a teammate merges on the second read.
extension DemoSource {
    func me() async throws -> String { "voce" }
    func title(repo: String, commit: String, by who: String?) async throws -> String? {
        "Carrinho lembra os itens ao voltar"
    }
    func pulls(repo: String, etag: String?) async throws -> Reply<[TeamEvent]> {
        guard repo.hasSuffix("aurora-api") else { return Reply(value: []) }
        return Reply(value: [event("p1", repo, "joao", .pullRequest, 540, "Limite de tentativas no login")])
    }
    func activity(repo: String, etag: String?) async throws -> Reply<[TeamEvent]> {
        guard repo.hasSuffix("aurora-web") else { return Reply(value: []) }
        let old = [
            event(
                "a1", repo, "gabriel", .push, 1100,
                UserDefaults.standard.bool(forKey: "english")
                    ? "feat(cart): keep the items when someone comes back (#48)" : "Tela de pagamento nova"),
            event("a2", repo, "davi", .branch, 4000, "Corrige link quebrado no guia"),
            event("a4", repo, "lia", .merge, 4900, "Total do carrinho com desconto"),
            event("a5", repo, "gabriel", .push, 6800, "Animação ao abrir o menu"),
            event("a6", repo, "joao", .merge, 8200, "Frete por CEP"),
            event("a7", repo, "bia", .merge, 9900, "Novo índice da documentação"),
            event("a8", repo, "lia", .merge, 12000, "Guarda os itens no navegador"),
        ]
        let opened = Date.now.timeIntervalSince(started)
        return Reply(
            value: (scene == "sing" && opened > 5 ? [event("a3", repo, "lia", .merge, opened - 5, nil)] : []) + old
        )
    }
    private func event(
        _ id: String, _ repo: String, _ who: String, _ kind: TeamEvent.Kind, _ ago: Double, _ title: String?
    ) -> TeamEvent {
        TeamEvent(
            id: id, repo: repo, who: who, kind: kind, date: .now.addingTimeInterval(-ago),
            branch: kind == .pullRequest ? "feat/limite-no-login" : "main",
            commit: "abc",
            title: title, url: URL(string: "https://github.com/\(repo)")!)
    }
}

/// A made-up day of commits, whatever the time is now: by hour of the working day, person and project.
extension DemoSource {
    private static let hours: [CommitDay: [(String, String)]] = [
        .today: [
            ("voce", "13433123344210"), ("bia", "01010010101000"), ("davi", "00112011010000"),
            ("gabriel", "00022101222100"), ("joao", "01231023321100"), ("lia", "00121112211000"),
        ],
        .yesterday: [
            ("voce", "01223113322100"), ("bia", "00101001000000"), ("davi", "01121012110000"),
            ("gabriel", "00121012210000"), ("joao", "00212012220000"), ("lia", "00112021120000"),
        ],
        .weekBefore: [
            ("voce", "01121012211000"), ("bia", "00110010100000"), ("davi", "00211011110000"),
            ("gabriel", "00112021221000"), ("joao", "01122113222110"), ("lia", "00101021010000"),
        ],
    ]

    /// `-who me -against week -chart hours -mates lia,joao -in aurora/aurora-web -outside YES -likeGitHub YES`
    static func commits(_ store: UserDefaults) -> CommitsChoice {
        var choice = CommitsChoice()
        choice.who = store.string(forKey: "who").flatMap(CommitsChoice.Who.init) ?? .all
        choice.against = store.string(forKey: "against").flatMap(CommitsChoice.Against.init) ?? .yesterday
        choice.style = store.string(forKey: "chart").flatMap(CommitsChoice.Style.init) ?? .climb
        for name in (store.string(forKey: "mates") ?? "").split(separator: ",") { choice.setMate(String(name), true) }
        if let repo = store.string(forKey: "in") { choice.pick(repo, of: follows) }
        choice.setOutside(store.bool(forKey: "outside"))
        choice.likeGitHub = store.bool(forKey: "likeGitHub")
        return choice
    }

    func tips(_ repos: [String]) async throws -> Reply<[String: String]> {
        if scene == "offline" { throw FetchError.offline }
        return Reply(value: Dictionary(uniqueKeysWithValues: repos.map { ($0, "tip") }))
    }

    func histories(_ repos: [String], days: [DateInterval]) async throws -> Reply<[String: CommitHistory]> {
        if scene == "offline" { throw FetchError.offline }
        var all = Dictionary(uniqueKeysWithValues: repos.map { ($0, CommitHistory(tip: "tip", commits: [])) })
        if scene == "partial" { all["aurora/aurora-docs"] = nil }
        // The day begins so that part of it has already gone by, at any time the demo is opened.
        let gone = Date.now.timeIntervalSince(days[0].start)
        let opening = min(7 * 3600, max(0, gone - 10.5 * 3600))
        for (day, range) in zip(CommitDay.allCases, days) where scene != "quiet" || day != .today {
            for (person, line) in (Self.hours[day] ?? []).enumerated() {
                for (hour, digit) in line.1.enumerated() {
                    for i in 0..<(digit.wholeNumberValue ?? 0) {
                        let repo = repos[(person + hour + i) % min(3, repos.count)]
                        let minute = Double((hour * 17 + i * 23 + person * 11) % 60)
                        let date = range.start.addingTimeInterval(opening + Double(hour) * 3600 + minute * 60)
                        guard day != .today || date <= .now, date < range.end else { continue }
                        all[repo]?.commits.append(
                            Commit(id: "\(day)-\(person)-\(hour)-\(i)", repo: repo, who: line.0, date: date))
                        all[repo]?.people.insert(line.0)
                    }
                }
            }
        }
        return Reply(value: all)
    }

    func opened(by me: String, days: [DateInterval]) async throws -> Reply<[Commit]> {
        // One for every other commit of the person, a little after it.
        let repos = Self.follows.map(\.repo) + ["voce/receitas"]
        let mine = try await histories(repos, days: days).value?.values.flatMap(\.commits).filter { $0.who == me }
        let half = (mine ?? []).sorted { $0.id < $1.id }.enumerated().filter { $0.offset % 2 == 0 }.map(\.element)
        return Reply(
            value: half.map { commit in
                let date = min(.now, commit.date.addingTimeInterval(240))
                return Commit(id: "pr-\(commit.id)", repo: commit.repo, who: me, date: date, kind: .opened)
            })
    }

    func pushed(since date: Date) async throws -> [String] { ["voce/receitas"] }
}

/// A made-up day of the coding agents, in thousands of tokens by hour, ending at the hour it is now.
extension DemoSource {
    /// `-usage both|claude|codex|empty|counting|absent`, or `real` to count what is on this Mac
    /// `-limit week|five|low|spent|old|waiting`
    private static func limits(_ scene: String, _ tools: Set<AITool>) -> [AITool: PlanLimit] {
        func window(_ minutes: Int, _ left: Double, _ hours: Double) -> PlanLimit.Window {
            .init(minutes: minutes, used: 100 - left, renews: .now.addingTimeInterval(hours * 3600))
        }
        let read = Date.now.addingTimeInterval(-240)
        let claude: [PlanLimit.Window]
        switch scene {
        case "week": claude = [window(10080, 37, 131)]
        case "five": claude = [window(300, 62, 2.1), window(10080, 44, 80)]
        case "low": claude = [window(300, 16, 1.4), window(10080, 38, 80)]
        case "spent": claude = [window(300, 9, 1.4), window(10080, 38, 80)]
        case "old": claude = [window(300, 30, -1.5), window(10080, 44, 80)]
        default: return [:]
        }
        let all: [AITool: PlanLimit] = [
            .claude: .init(readAt: scene == "old" ? .now.addingTimeInterval(-9000) : read, windows: claude),
            .codex: .init(readAt: read, windows: [window(10080, 71, 50)]),
        ]
        return all.filter { tools.contains($0.key) }
    }

    @MainActor static func usage(_ store: UserDefaults) -> UsageMonitor {
        let scene = store.string(forKey: "usage") ?? ""
        let tools: Set<AITool>
        switch scene {
        case "": return UsageMonitor(showing: nil, tools: [])
        case "real":
            let real = UsageMonitor(tools: Set(AITool.allCases))
            real.start()
            return real
        case "claude": tools = [.claude]
        case "codex": tools = [.codex]
        default: tools = Set(AITool.allCases)
        }
        let limit = store.string(forKey: "limit") ?? ""
        if scene == "counting" { return UsageMonitor(showing: nil, tools: tools) }
        let spent: [AITool: [Int]] = [
            .claude: [60, 210, 330, 280, 90, 260, 290], .codex: [0, 40, 90, 110, 20, 70, 80],
        ]
        let shares = [("aurora-web", 0.62), ("aurora-api", 0.3), ("aurora-docs", 0.08)]
        let hour = Calendar.current.component(.hour, from: .now)
        var entries: [UsageEntry] = []
        for (tool, list) in spent where scene != "empty" {
            for (i, thousands) in list.enumerated() where hour - 6 + i >= 0 {
                let date = Calendar.current.startOfDay(for: .now).addingTimeInterval(Double(hour - 6 + i) * 3600)
                for (name, share) in shares {
                    let new = Double(thousands) * 1000 * share
                    let tokens = Tokens(input: Int(new * 0.9), output: Int(new * 0.1), reread: Int(new * 11))
                    entries.append(UsageEntry(tool: tool, date: date, place: name, tokens: tokens))
                }
            }
        }
        if scene == "absent" { entries.removeAll { $0.tool == .codex } }
        return UsageMonitor(
            showing: UsageBoard(entries: entries, tools: tools), tools: tools,
            absent: scene == "absent" ? [.codex] : [], limits: limits(limit, tools), isLinked: !limit.isEmpty)
    }
}

/// A made-up Mac at work.
extension DemoSource {
    /// `-load normal|hot|slowed|paused|tight|calm|reading`, or `real` to look at this Mac
    @MainActor static func load(_ store: UserDefaults) -> LoadMonitor {
        let scene = store.string(forKey: "load") ?? ""
        switch scene {
        case "": return LoadMonitor(showing: nil, isOn: false)
        case "reading": return LoadMonitor(showing: nil, isOn: true)
        case "real":
            // It shows, slows and pauses for real, but nothing is written for the next time.
            let real = LoadMonitor(isOn: true, slowed: [], paused: [], save: { _ in }, savePaused: { _ in })
            real.start()
            return real
        case "calm": return LoadMonitor(showing: MacBoard(load: 4, tasks: [], system: 3), isOn: true)
        default: break
        }
        func task(
            _ id: String, _ kind: MacTask.Kind, _ name: String, _ detail: String, _ load: Double, _ memory: Double,
            kept: MacTask.Kept? = nil, canPause: Bool = false
        ) -> MacTask {
            let hold: MacTask.Hold? =
                id != "tests" ? nil : scene == "slowed" ? .slowed : scene == "paused" ? .paused : nil
            return MacTask(
                id: id, kind: kind, name: name, detail: detail, load: hold == .paused ? 0 : load,
                memory: UInt64(memory * 1_073_741_824), processes: [], hold: hold, kept: kept, canPause: canPause)
        }
        let tasks = [
            task("tests", .work(.tests), "Testes do aurora-web", "vitest, 6 processos", 34, 2.1, canPause: true),
            task("simulator", .simulator, "Simulador", "11 processos", 12, 3.4),
            task("claude", .agent(.claude), "Claude Code", "3 processos", 6, 0.9, kept: .agent),
            task("server", .work(.server), "Servidor do aurora-web", "vite, 2 processos", 4, 0.6, canPause: true),
            task(
                "terminal", .app("/System/Applications/Utilities/Terminal.app"), "Terminal", "4 processos", 1.2, 0.2,
                kept: .tool),
        ]
        return LoadMonitor(
            showing: MacBoard(
                load: scene == "hot" ? 91 : scene == "paused" ? 34 : 68, tasks: tasks, others: 1.8, othersCount: 14,
                system: 9),
            isOn: true, heat: scene == "hot" ? .hot : .normal, memory: scene == "tight" ? .tight : .plenty)
    }
}

/// A made-up year, always the same for the same day.
extension DemoSource {
    /// `-analytics year|rhythm|projects|runs|pulls|today -team YES -period 30|91|364 -in aurora/aurora-web`
    static func analytics(_ store: UserDefaults, _ tab: AnalyticsChoice.Tab) -> AnalyticsChoice {
        var choice = AnalyticsChoice()
        choice.tab = tab
        choice.scope = Scope(who: store.bool(forKey: "team") ? .everyone : .me, repo: store.string(forKey: "in"))
        choice.period = Period(rawValue: store.integer(forKey: "period")) ?? .month
        return choice
    }

    /// From 0 to 1.
    private func chance(_ day: Int, _ purpose: Int) -> Double {
        let it = sin(Double(day) * 127.1 + Double(purpose) * 311.7) * 43758.5453
        return it - it.rounded(.down)
    }

    /// What everybody did in a project on a day.
    private func work(_ repo: String, on day: Date) -> [Effort] {
        guard day <= .now, let place = Self.follows.firstIndex(where: { $0.repo == repo }) else { return [] }
        let n = Int(day.timeIntervalSinceReferenceDate / 86400)
        let isWeekend = Calendar.current.isDateInWeekend(day)
        // Holidays now and then, and days when everything lands at once.
        guard chance(n / 9, 3) > 0.06, chance(n, 1) > (isWeekend ? 0.6 : 0.05) else { return [] }
        let pace = (isWeekend ? 0.25 : 1) * (1 + 0.4 * sin(Double(n) / 23)) * (chance(n, 4) > 0.94 ? 2 : 1)
        let count = Int(pace * [14, 9, 4][place % 3] * (0.4 + 1.2 * chance(n, 5 + place)))
        let titles = ["feat: a", "feat: a", "feat: a", "fix: b", "fix: b", "chore: c", "docs: d", "e"]
        return (0..<count).compactMap { i in
            let spread = (chance(n, 30 + i) + chance(n, 60 + i) + chance(n, 90 + i)) / 3
            let date = day.addingTimeInterval((4 + 21 * spread) * 3600)
            guard date <= .now, Calendar.current.isDate(date, inSameDayAs: day) else { return nil }
            return Effort(
                id: "\(place)-\(n)-\(i)", repo: repo, date: date, isMine: chance(n, 120 + i) < 0.4,
                kind: Effort.Kind(title: titles[Int(chance(n, 150 + i) * 7.99)]))
        }
    }

    private func days(_ from: Date, _ to: Date) -> [Date] {
        let calendar = Calendar.current
        return (0...1000).lazy.compactMap {
            calendar.date(byAdding: .day, value: $0, to: calendar.startOfDay(for: from))
        }
        .prefix { $0 < to && $0 <= .now }.map(\.self)
    }

    /// The scenes without an answer, and "reading", which never ends.
    private func hold() async throws {
        switch scene {
        case "offline": throw FetchError.offline
        case "limit": throw FetchError.rateLimited(until: .now.addingTimeInterval(1500))
        case "reading": try? await Task.sleep(for: .seconds(3600))
        default: break
        }
    }

    func profile(from: Date, before: Date, to: Date) async throws -> Reply<ProfileYear> {
        try await hold()
        var counts: [String: Int] = [:]
        for day in days(from, to) {
            let mine = Self.follows.flatMap { work($0.repo, on: day) }.count(where: \.isMine)
            let name = day.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
            counts[name] = mine + mine / 3
        }
        return Reply(value: ProfileYear(counts: counts, before: counts.values.reduce(0, +) * 4 / 5))
    }

    func efforts(_ asks: [EffortAsk], me: String) async throws -> Reply<[EffortAsk: EffortPage]> {
        try await hold()
        let read = asks.filter { scene != "partial" || !$0.repo.hasSuffix("docs") }
        return Reply(
            value: Dictionary(
                uniqueKeysWithValues: read.map { ask in
                    let all = days(ask.days.start, ask.days.end).flatMap { work(ask.repo, on: $0) }
                    return (ask, EffortPage(efforts: all, older: ask.days.start.addingTimeInterval(-86400)))
                }))
    }

    func pullFacts(_ asks: [PullAsk], me: String) async throws -> Reply<[PullAsk: PullPage]> {
        try await hold()
        let since = Date.now.addingTimeInterval(-370 * 86400)
        return Reply(
            value: Dictionary(
                uniqueKeysWithValues: asks.map { ask in
                    let pulls = days(since, .now).flatMap { work(ask.repo, on: $0) }.enumerated()
                        .filter { $0.offset % 6 == 0 }.map { i, it in
                            let opened = it.day.addingTimeInterval(Double(it.hour) * 3600)
                            let merged = opened.addingTimeInterval(pow(chance(i, 7), 3) * 90 * 3600 + 600)
                            return PullFact(
                                id: it.id, repo: ask.repo, opened: opened, merged: merged < .now ? merged : nil,
                                isMine: it.isMine)
                        }
                    return (ask, PullPage(pulls: pulls))
                }))
    }

    func runFacts(repo: String, from: Date, to: Date, me: String) async throws -> Reply<RunFactsPage> {
        try await hold()
        let facts = days(from, to).flatMap { work(repo, on: $0) }.enumerated().filter { $0.offset % 2 == 0 }.map {
            i, it in
            RunFact(
                id: Int64(it.id.filter(\.isNumber)) ?? 0, repo: repo,
                started: it.day.addingTimeInterval(Double(it.hour) * 3600), seconds: 150 + 160 * chance(i, 8),
                outcome: chance(i, 9) < 0.12 ? .failure : .success, isMine: it.isMine)
        }
        return Reply(value: RunFactsPage(facts: facts))
    }
}

/// `-panel bar` clicks the icon; `-panel light` and `-panel dark` show the panel in a loose window, to take pictures.
@MainActor enum DemoPanel {
    private static var window: NSPanel?

    /// `-icons file.png` draws every style in many situations, enlarged, on a light and on a dark menu bar.
    private static func photograph(to path: String) {
        func run(_ id: String, _ done: Int, _ outcome: BarMark? = nil, running: Bool = true) -> BarItem {
            BarItem(id: id, done: done, total: 8, running: running, outcome: outcome)
        }
        let scenes: [BarScene] = [
            .init(), .init(waking: true), .init(items: [run("a", 0, running: false)]), .init(items: [run("a", 3)]),
            .init(items: [run("a", 8)]), .init(items: [run("a", 6), run("b", 2)]), .init(items: [run("a", 8, .passed)]),
            .init(items: [run("a", 5, .failed)]), .init(items: [run("a", 8, .passed), run("b", 3)]),
            .init(mark: .failed), .init(items: [run("a", 3, .cancelled)]), .init(mark: .unknown),
            .init(items: (0..<6).map { run("\($0)", $0) }), .init(items: [run("a", 3)], title: "Tests"),
        ]
        // With `-usage` and `-limit`, a limit near its end too. With `-load hot`, the heat.
        // With `-load paused`, the pause.
        let load = DemoSource.load(.standard)
        let low = DemoSource.usage(.standard).low.map(BarSign.low)
        let sign = load.heat.matters ? BarSign.hot : low ?? load.pausedTask.map { .paused($0.name) }
        let zoom: CGFloat = 3
        let cell = NSSize(width: 300, height: 84)
        let sheet = NSImage(size: NSSize(width: 7 * cell.width, height: 20 * cell.height), flipped: true) { _ in
            for (half, look) in [NSAppearance.Name.aqua, .darkAqua].enumerated() {
                NSAppearance(named: look)?.performAsCurrentDrawingAppearance {
                    let top = CGFloat(half) * 10 * cell.height
                    NSColor(white: look == .aqua ? 0.92 : 0.14, alpha: 1).setFill()
                    NSRect(x: 0, y: top, width: 7 * cell.width, height: 10 * cell.height).fill()
                    for (line, style) in BarStyle.allCases.enumerated() {
                        for (i, scene) in scenes.enumerated() {
                            var bar = BarAnimator(style: style)
                            bar.show(scene, style: style, now: 0)
                            bar.calm = true
                            var icon = StatusItem.image(bar.frame(at: 0), sign: sign)
                            if icon.isTemplate, look == .darkAqua { icon = whitened(icon) }
                            let x: CGFloat = CGFloat(i % 7) * cell.width + 8
                            let y: CGFloat = top + CGFloat(line * 2 + i / 7) * cell.height + 8
                            let size = NSSize(width: icon.size.width * zoom, height: icon.size.height * zoom)
                            let place = NSRect(origin: NSPoint(x: x, y: y), size: size)
                            icon.draw(
                                in: place, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
                                hints: nil)
                        }
                    }
                }
            }
            return true
        }
        guard let data = sheet.tiffRepresentation,
            let png = NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:])
        else { return }
        try? png.write(to: URL(fileURLWithPath: path))
    }

    /// What macOS does with a single-color image on a dark menu bar.
    private static func whitened(_ icon: NSImage) -> NSImage {
        NSImage(size: icon.size, flipped: false) { all in
            icon.draw(in: all)
            NSColor.white.setFill()
            all.fill(using: .sourceIn)
            return true
        }
    }

    static func open(model: AppModel, item: StatusItem) {
        if let path = UserDefaults.standard.string(forKey: "icons") { photograph(to: path) }
        // `-listeners file.txt` lists the apps that are recording, to check the silence during calls.
        if let path = UserDefaults.standard.string(forKey: "listeners") {
            try? Singer.listeners.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
        }
        guard let look = UserDefaults.standard.string(forKey: "panel") else { return }
        Task {
            try? await Task.sleep(for: .seconds(2))
            if look == "bar" { return item.click() }
            let tab = UserDefaults.standard.string(forKey: "settings").flatMap(SettingsTab.init)
            if let tab { model.settingsTab = tab }
            let view = UserDefaults.standard.string(forKey: "analytics").flatMap(AnalyticsChoice.Tab.init)
            if let view { model.analytics = DemoSource.analytics(UserDefaults.standard, view) }
            let shown = Group {
                if view != nil {
                    AnalyticsView().frame(width: AnalyticsView.size.width, height: AnalyticsView.size.height)
                        .clipShape(.rect(cornerRadius: 14))
                } else if tab == nil {
                    PanelView().background(.regularMaterial, in: .rect(cornerRadius: 14))
                } else {
                    SettingsView().clipShape(.rect(cornerRadius: 14))
                }
            }
            .environment(model)
            .padding(20)
            .background(look == "light" ? Color(white: 0.8) : Color(white: 0.2))
            let host = NSHostingView(rootView: shown)
            let panel = NSPanel(
                contentRect: NSRect(origin: NSPoint(x: 60, y: 60), size: host.fittingSize),
                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.appearance = NSAppearance(named: look == "light" ? .aqua : .darkAqua)
            panel.contentView = host
            // A picture shouldn't change with where the pointer happens to be.
            panel.ignoresMouseEvents = UserDefaults.standard.string(forKey: "snapshot") != nil
            panel.orderFrontRegardless()
            window = panel
            // `-snapshot file.png -wait 3` saves the panel after a few seconds and quits.
            guard let path = UserDefaults.standard.string(forKey: "snapshot") else { return }
            try? await Task.sleep(for: .seconds(max(1, UserDefaults.standard.double(forKey: "wait"))))
            panel.setContentSize(host.fittingSize)
            host.layoutSubtreeIfNeeded()
            if let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: bitmap)
                try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            NSApp.terminate(nil)
        }
    }
}
#endif
