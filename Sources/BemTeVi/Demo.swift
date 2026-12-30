#if DEBUG
import BirdCore
import BirdKit
import SwiftUI

/// Made-up situations to see the interface without depending on real CI. CONTRIBUTING.md lists the scenes:
/// `open -n "dist/Bem-te-vi (debug).app" --args -demo running`
struct DemoSource: RunsSource, TeamSource, CatalogSource, DetailsSource, CommitsSource {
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

/// `-panel bar` clicks the icon; `-panel light` and `-panel dark` show the panel in a loose window, to take pictures.
@MainActor enum DemoPanel {
    private static var window: NSPanel?

    /// `-icons file.png` draws the four styles in many situations, enlarged, on a light and on a dark menu bar.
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
        let zoom: CGFloat = 3
        let cell = NSSize(width: 235, height: 84)
        let sheet = NSImage(size: NSSize(width: 7 * cell.width, height: 16 * cell.height), flipped: true) { _ in
            for (half, look) in [NSAppearance.Name.aqua, .darkAqua].enumerated() {
                NSAppearance(named: look)?.performAsCurrentDrawingAppearance {
                    let top = CGFloat(half) * 8 * cell.height
                    NSColor(white: look == .aqua ? 0.92 : 0.14, alpha: 1).setFill()
                    NSRect(x: 0, y: top, width: 7 * cell.width, height: 8 * cell.height).fill()
                    for (line, style) in BarStyle.allCases.enumerated() {
                        for (i, scene) in scenes.enumerated() {
                            var bar = BarAnimator(style: style)
                            bar.show(scene, style: style, now: 0)
                            bar.calm = true
                            var icon = StatusItem.image(bar.frame(at: 0))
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
            let view = Group {
                if tab == nil {
                    PanelView().background(.regularMaterial, in: .rect(cornerRadius: 14))
                } else {
                    SettingsView().clipShape(.rect(cornerRadius: 14))
                }
            }
            .environment(model)
            .padding(20)
            .background(look == "light" ? Color(white: 0.8) : Color(white: 0.2))
            let host = NSHostingView(rootView: view)
            let panel = NSPanel(
                contentRect: NSRect(origin: NSPoint(x: 60, y: 60), size: host.fittingSize),
                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.appearance = NSAppearance(named: look == "light" ? .aqua : .darkAqua)
            panel.contentView = host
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
