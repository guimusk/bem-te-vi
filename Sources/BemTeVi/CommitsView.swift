import BirdCore
import SwiftUI

/// Today's commits in the panel: the number, the chart and the filter.
struct CommitsSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let openDetails: () -> Void
    #if DEBUG
    @State private var filtering = UserDefaults.standard.bool(forKey: "filter")
    #else
    @State private var filtering = false
    #endif

    var body: some View {
        TimelineView(.everyMinute) { time in
            let board = model.board(now: time.date)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Text("\(board.noun(2).capitalized) de hoje").font(.caption.weight(.medium)).foregroundStyle(
                        .secondary
                    )
                    .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    Button(board.filterName, systemImage: "line.3.horizontal.decrease") {
                        withAnimation(reduceMotion ? nil : Motion.change) { filtering.toggle() }
                    }
                    .buttonStyle(PillButton(weight: filtering ? .strong : .soft))
                    .accessibilityLabel(
                        "Filtrar \(board.choice.isLikeGitHub ? "as contribuições" : "os commits"): \(board.filterName)"
                    )
                    .accessibilityValue(filtering ? "aberto" : "fechado")
                }
                .padding(.horizontal, 14).padding(.top, 8).padding(.bottom, 4)
                if filtering {
                    CommitsFilter().padding(.horizontal, 8).padding(.bottom, 8)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -8)))
                }
                CommitsBody(board: board, now: time.date)
                if model.commitsMonitor.isReady(at: time.date, for: board.choice) {
                    Button(action: openDetails) {
                        HStack {
                            Text(board.choice.who == .me ? "Por projeto" : "Por pessoa e por projeto")
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                        }
                    }
                    .buttonStyle(RowLink()).padding(.top, 4)
                }
            }
        }
    }
}

/// The page behind the chart: the same choices, and how much each person and project did.
struct CommitsPage: View {
    @Environment(AppModel.self) private var model
    let close: () -> Void
    @State private var tall = false

    var body: some View {
        TimelineView(.everyMinute) { time in
            let board = model.board(now: time.date)
            VStack(alignment: .leading, spacing: 0) {
                PageTitle("Commits", close: close).padding(14)
                FitHeight(limit: FitHeight.panel) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            CommitsFilter().padding(.horizontal, 8).padding(.bottom, 10)
                            CommitsBody(board: board, now: time.date)
                            if model.commitsMonitor.isReady(at: time.date, for: board.choice) { parts(board) }
                        }
                        .padding(.bottom, 12)
                        .measured { tall = $0 > FitHeight.panel }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .slimScrollBar(shown: tall)
                }
            }
        }
    }

    @ViewBuilder private func parts(_ board: CommitsBoard) -> some View {
        let before = board.choice.against == .nothing ? nil : board.pastShort
        if !board.people.isEmpty {
            SectionTitle("Por pessoa, até esta hora")
            CommitsParts(parts: board.people, before: before, words: board.words)
        }
        SectionTitle("Por projeto, até esta hora")
        CommitsParts(parts: board.projects, before: before, words: board.words)
    }
}

/// The chart, or why there is none yet.
struct CommitsBody: View {
    @Environment(AppModel.self) private var model
    let board: CommitsBoard, now: Date

    var body: some View {
        let monitor = model.commitsMonitor
        let counted = Set(board.projects.map(\.name))
        let missesOpened = board.choice.isLikeGitHub && monitor.missesOpened
        let missing = monitor.missing.filter(counted.contains) + (missesOpened ? ["seus PRs e issues"] : [])
        VStack(alignment: .leading, spacing: 6) {
            if monitor.isReady(at: now, for: board.choice) {
                CommitsChart(board: board)
                if board.choice.who == .team, board.rows.count == 1 {
                    Text("Escolha no filtro com quem comparar.").font(.caption).foregroundStyle(.secondary)
                }
                if !missing.isEmpty {
                    Label(
                        "Não consegui ler agora: \(missing.joined(separator: ", "))",
                        systemImage: "exclamationmark.triangle"
                    )
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            } else if monitor.missing.isEmpty, !missesOpened, model.notice?.blind != true {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Contando…").foregroundStyle(.secondary)
                }
                .padding(.vertical, 10)
            } else {
                Text("Não consegui contar agora. Tento de novo sozinho.")
                    .font(.callout).foregroundStyle(.secondary).padding(.vertical, 8)
            }
        }
        .padding(.horizontal, 14)
    }
}

/// Who, against what, in which projects and in which chart. It is remembered as the person leaves it.
private struct CommitsFilter: View {
    @Environment(AppModel.self) private var model
    /// More than this and the filter would take the whole panel. The others are in Settings.
    private static let limit = 12

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 11) {
            field("Quem") {
                CapsuleChoice(
                    title: "Quem", choices: CommitsChoice.Who.allCases, selection: $model.commits.who, label: \.title)
            }
            if model.commits.who == .team {
                field("Colegas, até \(CommitsChoice.mateLimit)") { mates }
            } else {
                field("Comparar com") { AgainstChoice() }
            }
            if model.commits.who == .me {
                field("Contar") {
                    CapsuleChoice(
                        title: "Contar", choices: [false, true], selection: $model.commits.likeGitHub
                    ) { $0 ? "Como no GitHub" : "Só commits" }
                }
            }
            field("Projetos") { projects }
            field("Gráfico") {
                CapsuleChoice(
                    title: "Gráfico", choices: CommitsChoice.Style.allCases, selection: $model.commits.style,
                    label: \.title)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: .rect(cornerRadius: 12, style: .continuous))
    }

    private func field(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            content()
        }
    }

    @ViewBuilder private var mates: some View {
        let all = model.mateChoices
        if all.isEmpty {
            Text("Ninguém mais fez commit nos seus projetos.").font(.callout).foregroundStyle(.secondary)
        } else {
            let shown = few(all) { model.commits.has(mate: $0) }
            Flow {
                ForEach(shown, id: \.self) { name in
                    let on = model.commits.has(mate: name)
                    Button(Words.short(name, 24)) { model.commits.setMate(name, !on) }
                        .buttonStyle(Chip(active: on))
                        .disabled(!on && model.commits.mates.count >= CommitsChoice.mateLimit)
                        .accessibilityAddTraits(on ? .isSelected : [])
                }
                if shown.count < all.count { rest }
            }
        }
    }

    private var projects: some View {
        let counted = model.commits.counted(model.follows)
        let reach = model.commits.reach(model.follows)
        let all = counted.count == reach.count
        let shown = few(reach) { !all && counted.contains($0) }
        return Flow {
            Button("Todos") { model.commits.pickAll() }.buttonStyle(Chip(active: all))
                .accessibilityAddTraits(all ? .isSelected : [])
            if reach.count > 1 {
                ForEach(shown, id: \.self) { id in
                    let on = !all && counted.contains(id)
                    Button(Words.short(model.follow(id)?.shortRepo ?? "Fora da lista", 28)) {
                        model.commits.pick(id, of: model.follows)
                    }
                    .buttonStyle(Chip(active: on))
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
                if shown.count < reach.count { rest }
            }
        }
    }

    /// The first ones, and every one that is picked.
    private func few(_ all: [String], _ picked: (String) -> Bool) -> [String] {
        all.enumerated().filter { $0.offset < Self.limit || picked($0.element) }.map(\.element)
    }

    private var rest: some View {
        Button("Mais nos Ajustes") {
            model.settingsTab = .commits
            model.openSettings()
        }
        .buttonStyle(PillButton(weight: .quiet))
    }
}

/// Against yesterday, the same day of last week, or nothing.
struct AgainstChoice: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var model = model
        let week = CommitsBoard.weekBefore(Calendar.current.component(.weekday, from: .now)).0
        CapsuleChoice(
            title: "Comparar com", choices: CommitsChoice.Against.allCases, selection: $model.commits.against
        ) {
            switch $0 {
            case .yesterday: "Ontem"
            case .week: week.prefix(1).uppercased() + week.dropFirst()
            case .nothing: "Nada"
            }
        }
    }
}

extension CommitsChoice.Who {
    var title: String {
        switch self {
        case .all: "Total"
        case .me: "Só eu"
        case .team: "Colegas"
        }
    }
}

extension CommitsBoard {
    /// What the filter's button says: "Só eu em 2 projetos".
    fileprivate var filterName: String {
        Words.short([choice.who.title, scope].compactMap { $0 }.joined(separator: " "), 30)
    }
}

extension AppModel {
    func board(now: Date, choice: CommitsChoice? = nil) -> CommitsBoard {
        CommitsBoard(
            histories: commitsMonitor.histories, opened: commitsMonitor.opened ?? [], choice: choice ?? commits,
            me: commitsMonitor.me, follows: follows, now: now)
    }

    /// Who can be picked: the ones who have been committing and the ones picked before, even if they stopped.
    var mateChoices: [String] {
        let found = commitsMonitor.teammates
        let known = Set(found.map { $0.lowercased() })
        return (found + commits.mates.filter { !known.contains($0.lowercased()) })
            .sorted { $0.lowercased() < $1.lowercased() }
    }
}

// MARK: - Settings

struct CommitsSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        SettingsGroup {
            SettingsSwitch("Mostrar no painel", isOn: $model.commits.isShown)
            SettingsSwitch(
                "Número na barra de menus",
                detail:
                    "Ao lado do pássaro, quando nada está rodando. Se a barra estiver cheia, o macOS pode esconder o ícone.",
                isOn: $model.commits.inBar)
        }
        VStack(alignment: .leading, spacing: 7) {
            SettingsHeading("Gráfico")
            HStack(spacing: 8) {
                ForEach(CommitsChoice.Style.allCases, id: \.self) {
                    StyleCard(style: $0, selection: $model.commits.style)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Gráfico")
        }
        SettingsGroup("No painel", note: "É a mesma escolha do filtro: o que você muda lá aparece aqui.") {
            SettingsRow("Mostrar") {
                CapsuleChoice(
                    title: "Mostrar", choices: CommitsChoice.Who.allCases, selection: $model.commits.who, label: \.title
                )
            }
            if model.commits.who != .team { SettingsRow("Comparar com") { AgainstChoice() } }
            SettingsSwitch(
                "Contar como no GitHub",
                detail:
                    "Vale para “Só eu”. Soma os seus merges e os PRs e issues que você abriu, em todos os seus projetos, como no seu perfil.",
                isOn: $model.commits.likeGitHub)
        }
        SettingsGroup("Colegas na comparação", note: mateNote) {
            let names = model.mateChoices
            if names.isEmpty { SettingsRow("Ninguém por enquanto") }
            ForEach(names, id: \.self) { name in
                let isOn = Binding(
                    get: { model.commits.has(mate: name) }, set: { model.commits.setMate(name, $0) })
                SettingsSwitch(name, isOn: isOn)
                    .disabled(!isOn.wrappedValue && model.commits.mates.count >= CommitsChoice.mateLimit)
            }
        }
        SettingsGroup(
            "Projetos que contam", note: "Contam os commits que chegaram à branch principal, sem os de merge."
        ) {
            let counted = model.commits.counted(model.follows)
            ForEach(model.follows) { follow in
                SettingsSwitch(
                    follow.shortRepo,
                    isOn: Binding(
                        get: { counted.contains(follow.id) },
                        set: { model.commits.setCounting(follow.id, $0, of: model.follows) })
                )
                .disabled(counted == [follow.id])
            }
            SettingsSwitch(
                "Também o que eu faço fora da lista", detail: "Só os seus commits, nos outros projetos da sua conta.",
                isOn: Binding(get: { model.commits.outside }, set: { model.commits.setOutside($0) }))
        }
    }

    private var mateNote: String {
        model.commits.mates.count >= CommitsChoice.mateLimit
            ? "Já são \(CommitsChoice.mateLimit). Desligue um para escolher outro."
            : "Até \(CommitsChoice.mateLimit) por vez. A lista vem de quem fez commit nos seus projetos."
    }
}

private struct StyleCard: View {
    let style: CommitsChoice.Style
    @Binding var selection: CommitsChoice.Style
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    var body: some View {
        let chosen = style == selection
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Button {
            selection = style
        } label: {
            VStack(spacing: 8) {
                CommitsSample(style: style)
                HStack(spacing: 5) {
                    Text(style.title).font(.system(size: 13, weight: chosen ? .semibold : .medium))
                    if chosen { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)) }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 14).padding(.bottom, 12)
            .background(Theme.paper.opacity(chosen ? 0.1 : hovering ? 0.08 : 0.05), in: shape)
            .overlay { shape.strokeBorder(Theme.paper.opacity(chosen ? 0.9 : 0), lineWidth: 1.5) }
            .contentShape(shape)
        }
        .buttonStyle(CardPress())
        .onHover { hovering = $0 }
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: chosen)
        .animation(Motion.hover, value: hovering)
        .accessibilityLabel(style.title)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}
