import BirdCore
import SwiftUI

/// What the person is looking at in the analytics. Kept while the app is open.
struct AnalyticsChoice: Equatable {
    enum Tab: String, CaseIterable, Identifiable {
        case year, rhythm, projects, runs, pulls, today
        var id: Self { self }

        var title: String {
            switch self {
            case .year: "Analytics"
            case .rhythm: "Ritmo"
            case .projects: "Projetos"
            case .runs: "CI"
            case .pulls: "Pull requests"
            case .today: "Hoje"
            }
        }
        var symbol: String {
            switch self {
            case .year: "chart.bar.xaxis"
            case .rhythm: "clock"
            case .projects: "folder"
            case .runs: "checkmark.circle"
            case .pulls: "arrow.triangle.merge"
            case .today: "chart.line.uptrend.xyaxis"
            }
        }
        var hasPeriod: Bool { self != .year && self != .today }
    }
    var tab = Tab.year
    var scope = Scope()
    var period = Period.month
    var day = Calendar.current.startOfDay(for: .now)
}

struct AnalyticsView: View {
    static let size = NSSize(width: 960, height: 700)
    static let smallest = NSSize(width: 900, height: 480)
    @Environment(AppModel.self) private var model
    @State private var whisper = Whisper()

    var body: some View {
        @Bindable var model = model
        let choice = model.analytics
        HStack(spacing: 0) {
            Sidebar(tab: $model.analytics.tab)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Text(choice.tab.title).font(.system(size: 19, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 12)
                    controls
                }
                .padding(.horizontal, 24).padding(.top, 16).padding(.bottom, 14)
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if model.follows.isEmpty {
                            Text("Adicione um projeto no painel para ver as análises.").foregroundStyle(Theme.muted)
                        } else {
                            page
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(.horizontal, 24).padding(.bottom, 24)
                }
                .scrollBounceBehavior(.basedOnSize)
                .slimScrollBar()
                // Each view starts at the top.
                .id(choice.tab)
            }
            .overlay { WhisperView() }
            .coordinateSpace(.named(Whisper.space))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.ink)
        .foregroundStyle(Theme.paper)
        .tint(Theme.paper)
        .font(.system(size: 13))
        .environment(whisper)
        .onChange(of: choice) { whisper.tell(nil) }
        .onChange(of: choice.tab, initial: true) { model.watchesToday = choice.tab == .today }
    }

    @ViewBuilder private var page: some View {
        switch model.analytics.tab {
        case .year: YearPage()
        case .rhythm: RhythmPage()
        case .projects: ProjectsPage()
        case .runs: RunsPage()
        case .pulls: PullsPage()
        case .today: TodayPage()
        }
    }

    @ViewBuilder private var controls: some View {
        @Bindable var model = model
        CapsuleChoice(title: "Quem", choices: [.me, .everyone], selection: $model.analytics.scope.who) {
            $0 == .me ? "Eu" : "Equipe"
        }
        if model.analytics.tab.hasPeriod {
            CapsuleChoice(title: "Período", choices: Period.allCases, selection: $model.analytics.period) {
                switch $0 {
                case .month: "30 dias"
                case .quarter: "90 dias"
                case .year: "12 meses"
                }
            }
        }
        if model.analytics.tab == .today {
            CapsuleChoice(
                title: "Gráfico", choices: CommitsChoice.Style.allCases, selection: $model.commits.style, label: \.title
            )
        }
        if model.analytics.tab != .projects, model.follows.count > 1 {
            Menu {
                Picker("Projeto", selection: $model.analytics.scope.repo) {
                    Text("Todos os projetos").tag(String?.none)
                    Divider()
                    ForEach(model.follows.sorted { $0.shortRepo.lowercased() < $1.shortRepo.lowercased() }) {
                        Text($0.shortRepo).tag(Optional($0.id))
                    }
                }
                .pickerStyle(.inline).labelsHidden()
            } label: {
                HStack(spacing: 6) {
                    Text(model.analytics.scope.repo.map { Words.short(model.shortName($0), 22) } ?? "Todos os projetos")
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                }
            }
            .menuStyle(.button).buttonStyle(PillButton()).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("Projeto")
        }
    }
}

private struct Sidebar: View {
    @Binding var tab: AnalyticsChoice.Tab
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var space

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(AnalyticsChoice.Tab.allCases) { item in
                let active = tab == item
                Button {
                    tab = item
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: item.symbol).font(.system(size: 13, weight: .medium)).frame(width: 18)
                        Text(item.title).font(.system(size: 13, weight: active ? .semibold : .medium))
                        Spacer(minLength: 0)
                    }
                }
                .buttonStyle(SidebarButton(active: active, space: space))
                .accessibilityAddTraits(active ? .isSelected : [])
            }
            .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: tab)
            Spacer()
        }
        .padding(.horizontal, 10)
        // Room for the window's buttons, which sit on top of the sidebar.
        .padding(.top, 52)
        .frame(width: 180)
        .frame(maxHeight: .infinity)
        .background(Theme.sidebar)
    }
}

extension AppModel {
    func shortName(_ id: String) -> String {
        follow(id)?.shortRepo ?? id.split(separator: "/").last.map(String.init) ?? id
    }
}

// MARK: - Reading

/// Reads what a view needs and shows it. While the first reading goes on, how far it is; if it stops, why.
private struct Reading<Content: View>: View {
    @Environment(AppModel.self) private var model
    let need: AnalyticsReader.Need
    var compact = false
    @ViewBuilder let content: () -> Content
    @State private var tries = 0
    private struct Turn: Hashable { let need: AnalyticsReader.Need, tries: Int }

    var body: some View {
        let reader = model.reader
        VStack(alignment: .leading, spacing: 18) {
            if reader.has(need) {
                content()
                let missing = reader.missing(for: need).map(model.shortName).sorted()
                if !missing.isEmpty, !compact {
                    note("Não consegui ler agora: \(Words.short(missing.joined(separator: ", "), 90))")
                }
            } else if let trouble = reader.trouble {
                VStack(alignment: .leading, spacing: 10) {
                    Text(words(trouble)).foregroundStyle(Theme.muted)
                    Button("Tentar de novo") { tries += 1 }.buttonStyle(PillButton())
                }
                .padding(.vertical, compact ? 4 : 40)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Lendo o GitHub…").foregroundStyle(Theme.muted)
                    Capsule().fill(Tone.steps[0]).frame(width: 220, height: 5)
                        .overlay(alignment: .leading) {
                            Capsule().fill(Tone.gold).frame(width: max(5, 220 * reader.progress), height: 5)
                        }
                        .animation(.smooth(duration: 0.4), value: reader.progress)
                }
                .padding(.vertical, compact ? 4 : 40)
                .accessibilityElement(children: .combine)
                .accessibilityValue("\(Int(reader.progress * 100))%")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: Turn(need: need, tries: tries)) {
            repeat {
                await reader.load(need)
                // Quiet while it is looked at: what is new comes every five minutes.
                try? await Task.sleep(for: .seconds(300))
            } while !Task.isCancelled
        }
    }

    private func note(_ words: String) -> some View {
        Label(words, systemImage: "exclamationmark.triangle").font(.system(size: 12)).foregroundStyle(Theme.muted)
    }

    private func words(_ trouble: FetchError) -> String {
        switch trouble {
        case .offline: "Sem internet."
        case .rateLimited(let until): "O limite do GitHub está perto do fim. Ele volta às \(Words.clock(until))."
        case .ghMissing, .ghLoggedOut, .unauthorized: "A conta do GitHub precisa de um novo login. Veja em Ajustes."
        default: "O GitHub não respondeu agora."
        }
    }
}

/// How the numbers were counted, in small print.
private struct Rule: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.system(size: 11.5)).foregroundStyle(Theme.muted) }
    static let commits = "Commits que chegaram à branch principal, sem merges nem robôs."
}

private func commits(_ count: Int) -> String { Say.count(count, "commit", "commits") }

private func columns(_ period: Period, _ make: (Int, DateInterval) -> Columns.Column) -> [Columns.Column] {
    period.columns(now: .now).enumerated().map { make($0.offset, $0.element) }
}

private func columns(_ period: Period, _ counts: [Int]) -> [Columns.Column] {
    columns(period) { i, days in
        let count = counts.indices.contains(i) ? counts[i] : 0
        return .init(
            label: Say.day(days.start), tell: "\(Say.span(days)): \(commits(count))",
            parts: [(Tone.gold, Double(count))])
    }
}

// MARK: - The views

private struct YearPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let scope = model.analytics.scope
        // For the person alone, GitHub already has the whole year counted, in every project.
        let isProfile = scope == Scope()
        Reading(need: isProfile ? .profile : .efforts(since: YearBoard.start(now: .now))) {
            let year =
                isProfile
                ? YearBoard(
                    counts: model.reader.profile?.counts ?? [:], before: model.reader.profile?.before, now: .now)
                : YearBoard(model.reader.efforts, scope: scope, now: .now)
            show(year, isProfile)
        }
    }

    private func words(_ count: Int, _ isProfile: Bool) -> String {
        isProfile ? Say.count(count, "contribuição", "contribuições") : commits(count)
    }

    @ViewBuilder private func show(_ year: YearBoard, _ isProfile: Bool) -> some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 12) {
            BigNumber(count: year.total, words: isProfile ? "contribuições em um ano" : "commits em um ano")
            Stats(items: stats(year))
        }
        YearMap(year: year, words: { words($0, isProfile) }, picked: $model.analytics.day)
        Pair {
            Card("Por mês") {
                Columns(
                    "Por mês",
                    year.months.map {
                        .init(
                            label: Say.month($0.start, short: true),
                            tell: "\(Say.month($0.start)): \(words($0.count, isProfile))",
                            parts: [(Tone.gold, Double($0.count))])
                    })
            }
            day(year, isProfile)
        }
        Rule(isProfile ? "Contadas pelo GitHub, como no seu perfil." : Rule.commits)
    }

    private func stats(_ year: YearBoard) -> [(value: String, name: String)] {
        var items: [(value: String, name: String)] = []
        if let growth = year.growth {
            // Many times over, a percentage says nothing.
            items.append(
                growth >= 200
                    ? ("\(Say.number(growth / 100 + 1))×", "o ano anterior")
                    : ("\(abs(growth))%", "a \(growth < 0 ? "menos" : "mais") que no ano anterior"))
        }
        items.append((Say.number(year.active), "dias ativos"))
        items.append((Say.number(year.streak), "dias úteis seguidos"))
        if let best = year.best { items.append((Say.number(best.count), "em \(Say.day(best.date)), o melhor dia")) }
        return items
    }

    private func day(_ year: YearBoard, _ isProfile: Bool) -> some View {
        let picked = model.analytics.day
        let count = year.days.first { $0.date == picked }?.count ?? 0
        let name = Calendar.current.isDateInToday(picked) ? "Hoje" : Say.fullDay(picked)
        return Card("\(name.prefix(1).uppercased() + name.dropFirst()): \(Say.number(count))") {
            if count == 0 {
                Text("Nada neste dia.").foregroundStyle(Theme.muted)
            } else {
                Reading(need: .day(picked), compact: true) {
                    let shares = YearBoard.projects(of: picked, in: model.reader.efforts, scope: model.analytics.scope)
                    Bars(rows: rows(shares, total: count, isProfile))
                }
            }
        }
    }

    /// The profile also counts merges, pull requests, issues and other projects: they go together in the last line.
    private func rows(_ shares: [Share<String>], total: Int, _ isProfile: Bool) -> [Bars.Row] {
        let limit = 5
        var rows = shares.prefix(limit).map { Bars.Row(name: model.shortName($0.key), count: $0.count) }
        let rest = shares.dropFirst(limit)
        if !rest.isEmpty {
            rows.append(.init(name: "mais \(rest.count) projetos", count: rest.reduce(0) { $0 + $1.count }))
        }
        let others = total - shares.reduce(0) { $0 + $1.count }
        if isProfile, others > 0 { rows.append(.init(name: "PRs, merges e outros", count: others)) }
        return rows
    }
}

private struct RhythmPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let choice = model.analytics
        Reading(need: .efforts(since: choice.period.start(now: .now))) {
            let board = RhythmBoard(model.reader.efforts, scope: choice.scope, period: choice.period, now: .now)
            Stats(items: [
                (board.topHour.map { "\($0)h" } ?? "—", "a hora mais cheia"),
                (board.topDay.map { Say.weekdays[$0] } ?? "—", "o dia mais cheio"),
                ("\(board.weekend)%", "no fim de semana"),
            ])
            Card("Dia e hora") { HoursMap(board: board, words: commits) }
            Card("Ao longo do período") { Columns("Ao longo do período", columns(choice.period, board.columns)) }
            Rule(Rule.commits)
        }
    }
}

private struct ProjectsPage: View {
    @Environment(AppModel.self) private var model
    private static let limit = 8

    var body: some View {
        let choice = model.analytics
        Reading(need: .efforts(since: choice.period.start(now: .now))) {
            let scope = Scope(who: choice.scope.who)
            let board = ProjectsBoard(model.reader.efforts, scope: scope, period: choice.period, now: .now)
            let shown = board.projects.prefix(Self.limit)
            BigNumber(count: board.total, words: "commits no período")
            Pair {
                Card("Por projeto") { Bars(rows: projects(board)) }
                Card("Por tipo") {
                    Bars(
                        rows: board.kinds.map {
                            .init(name: $0.key.title, count: $0.count, share: share($0.count, board.total))
                        }, nameWidth: 88)
                }
            }
            Card("Cada projeto no período") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 20), count: 4), spacing: 18) {
                    ForEach(shown, id: \.key) { project in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(model.shortName(project.key)).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                                .truncationMode(.middle)
                            Columns(
                                model.shortName(project.key), columns(choice.period, board.columns[project.key] ?? []),
                                height: 56, labels: false)
                        }
                    }
                }
            }
            Rule("\(Rule.commits) O tipo vem do começo do título, como em “feat:” e “fix:”.")
        }
    }

    private func share(_ count: Int, _ total: Int) -> Int {
        total == 0 ? 0 : Int((Double(count) / Double(total) * 100).rounded())
    }

    private func projects(_ board: ProjectsBoard) -> [Bars.Row] {
        var rows = board.projects.prefix(Self.limit).map {
            Bars.Row(name: model.shortName($0.key), count: $0.count, share: share($0.count, board.total))
        }
        let rest = board.projects.dropFirst(Self.limit)
        if !rest.isEmpty {
            let count = rest.reduce(0) { $0 + $1.count }
            rows.append(
                .init(
                    name: rest.count == 1 ? "mais 1 projeto" : "mais \(rest.count) projetos", count: count,
                    share: share(count, board.total)))
        }
        return rows
    }
}

extension Effort.Kind {
    fileprivate var title: String {
        switch self {
        case .feature: "Novidades"
        case .fix: "Correções"
        case .upkeep: "Manutenção"
        case .text: "Textos"
        case .other: "Sem tipo"
        }
    }
}

private struct RunsPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let choice = model.analytics
        Reading(need: .runs(since: choice.period.start(now: .now))) {
            let board = RunsBoard(model.reader.runs, scope: choice.scope, period: choice.period, now: .now)
            if board.total == 0 {
                Text("Nenhuma execução neste período.").foregroundStyle(Theme.muted).padding(.vertical, 40)
            } else {
                Stats(items: [
                    ("\(board.rate ?? 0)%", "passaram"),
                    (Say.number(board.total), board.total == 1 ? "execução" : "execuções"),
                    (board.seconds.map(Words.duration) ?? "—", "por execução"),
                    ("\(Say.number(Int((board.spent / 3600).rounded()))) h", "rodando, no total"),
                ])
                Card("Execuções") {
                    Columns(
                        "Execuções",
                        columns(choice.period) { i, days in
                            let it = board.columns.indices.contains(i) ? board.columns[i] : .init()
                            return .init(
                                label: Say.day(days.start),
                                tell:
                                    "\(Say.span(days)): \(Say.count(it.passed, "passou", "passaram")), \(Say.count(it.failed, "falhou", "falharam"))",
                                parts: [(Tone.good, Double(it.passed)), (Tone.bad, Double(it.failed))])
                        })
                    HStack(spacing: 14) {
                        Key(name: "Passou", color: Tone.good)
                        Key(name: "Falhou", color: Tone.bad)
                    }
                    .accessibilityHidden(true)
                }
                Pair {
                    Card("Tempo de cada execução") {
                        Columns(
                            "Tempo de cada execução",
                            columns(choice.period) { i, days in
                                let seconds = board.columns.indices.contains(i) ? board.columns[i].seconds : nil
                                return .init(
                                    label: Say.day(days.start),
                                    tell: "\(Say.span(days)): \(seconds.map(Words.duration) ?? "nenhuma execução")",
                                    parts: [(Tone.gold, seconds ?? 0)])
                            })
                    }
                    failures(board)
                }
                Rule(
                    "Do GitHub Actions, sem as canceladas. O tempo é o do meio: metade levou menos, metade levou mais.")
            }
        }
    }

    @ViewBuilder private func failures(_ board: RunsBoard) -> some View {
        let latest = Array(board.failures.prefix(AnalyticsReader.stepLimit))
        Card(latest.count < board.failed ? "Onde falhou, nas últimas \(latest.count)" : "Onde falhou") {
            if latest.isEmpty {
                Text("Nada falhou neste período.").foregroundStyle(Theme.muted)
            } else {
                Reading(need: .steps(latest), compact: true) {
                    let names = latest.map { model.reader.steps[$0.id] ?? "" }.map { $0.isEmpty ? "Sem detalhes" : $0 }
                    let counts = Dictionary(names.map { ($0, 1) }, uniquingKeysWith: +)
                    let sorted = counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
                    Bars(rows: sorted.prefix(6).map { .init(name: Words.step($0.key), count: $0.value) })
                }
            }
        }
    }
}

private struct PullsPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let choice = model.analytics
        Reading(need: .pulls(since: choice.period.start(now: .now))) {
            let board = PullsBoard(model.reader.pulls, scope: choice.scope, period: choice.period, now: .now)
            if board.opened + board.merged == 0 {
                Text("Nenhum pull request neste período.").foregroundStyle(Theme.muted).padding(.vertical, 40)
            } else {
                Stats(items: [
                    (Say.number(board.opened), board.opened == 1 ? "aberto" : "abertos"),
                    (Say.number(board.merged), "com merge"),
                    (board.wait.map(Words.duration) ?? "—", "até o merge"),
                    (Say.number(board.unmerged), "ainda sem merge"),
                ])
                Card("Merges") {
                    Columns(
                        "Merges",
                        columns(choice.period) { i, days in
                            let it = board.columns.indices.contains(i) ? board.columns[i] : .init()
                            return .init(
                                label: Say.day(days.start),
                                tell:
                                    "\(Say.span(days)): \(Say.count(it.merged, "merge", "merges")), \(Say.count(it.opened, "PR aberto", "PRs abertos"))",
                                parts: [(Tone.gold, Double(it.merged))])
                        })
                }
                Card("Tempo até o merge") {
                    Bars(rows: board.waits.map { .init(name: $0.key.title, count: $0.count) })
                }
                Rule("O tempo até o merge é o do meio: metade levou menos, metade levou mais.")
            }
        }
    }
}

extension PullsBoard.Wait {
    fileprivate var title: String {
        switch self {
        case .hour: "Até 1 h"
        case .morning: "1 a 4 h"
        case .day: "4 a 24 h"
        case .days: "1 a 3 dias"
        case .longer: "Mais de 3 dias"
        }
    }
}

/// The same chart as in the panel, for what is picked here.
private struct TodayPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        TimelineView(.everyMinute) { time in
            let board = board(time.date)
            VStack(alignment: .leading, spacing: 18) {
                CommitsBody(board: board, now: time.date).padding(.horizontal, -14)
                if model.commitsMonitor.isReady(at: time.date, for: board.choice), board.total > 0 {
                    Card("Por projeto, até esta hora") {
                        let shown = board.projects.sorted { $0.count > $1.count }.filter { $0.count > 0 }.prefix(10)
                        Bars(rows: shown.map { .init(name: $0.name, count: $0.count) })
                    }
                }
            }
        }
    }

    private func board(_ now: Date) -> CommitsBoard {
        var choice = model.commits
        let scope = model.analytics.scope
        choice.who = scope.who == .me ? .me : .all
        choice.pickAll()
        if let repo = scope.repo { choice.pick(repo, of: model.follows) }
        return model.board(now: now, choice: choice)
    }
}
