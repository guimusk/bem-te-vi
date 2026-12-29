import BirdCore
import SwiftUI

/// Where the person picks the projects to follow, and what they want from each.
struct ProjectsView: View {
    private enum Tab: String, CaseIterable { case followed, reach }

    @Environment(AppModel.self) private var model
    /// The way back, in the panel. In the settings there is none, and the list takes the room the window has.
    var close: (() -> Void)?
    @State private var tab = Tab.reach
    @State private var search = ""
    @State private var owner: String?
    /// The project whose choices are open.
    @State private var expanded: String?
    /// The rows of the first tab. One that is turned off stays there until the person leaves, so it can be undone.
    @State private var listed: [String] = []
    @State private var adding = false
    @State private var tall = false
    @State private var addError: String?
    @FocusState private var searching: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let close { PageTitle("Projetos", close: close) }
            CapsuleChoice(
                title: "Lista", choices: Tab.allCases, selection: Binding(get: { tab }, set: { show($0) })
            ) { $0 == .followed ? "Acompanhando \(model.follows.count)" : "Ao seu alcance" }
            switch tab {
            case .followed: followed
            case .reach: reach
            }
        }
        .padding(close == nil ? 0 : 14)
        .frame(maxHeight: close == nil ? .infinity : nil, alignment: .top)
        .onAppear(perform: start)
        .task { await model.notifier.check() }
    }

    private func start() {
        // Not tied to the view: closing the panel halfway doesn't throw away what was read.
        Task { await model.catalog.load() }
        show(model.follows.isEmpty ? .reach : .followed)
        #if DEBUG
        let store = UserDefaults.standard
        if let tab = store.string(forKey: "tab").flatMap(Tab.init) { show(tab) }
        search = store.string(forKey: "search") ?? ""
        expanded = store.string(forKey: "expanded")
        #endif
    }

    private func show(_ next: Tab) {
        tab = next
        expanded = nil
        listed = model.follows.map(\.repo)
        searching = next == .reach
    }

    // MARK: - On the list

    @ViewBuilder private var followed: some View {
        if listed.isEmpty {
            SettingsGroup {
                SettingsRow(
                    "Você ainda não acompanha nenhum projeto", detail: "Escolha entre os que a sua conta alcança."
                ) {
                    Button("Escolher") { show(.reach) }
                }
            }
        } else if close == nil {
            list { ForEach(listed, id: \.self) { row($0, project: known($0), first: $0 == listed.first) } }
        } else {
            FitHeight(limit: Self.height) {
                list { ForEach(listed, id: \.self) { row($0, project: known($0), first: $0 == listed.first) } }
            }
        }
    }

    /// The rows on a card. The scroll bar stays out of it, at the edge of the window.
    private func list(@ViewBuilder _ rows: () -> some View) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, content: rows)
                .measured { tall = $0 > Self.height }
                .padding(.horizontal, 12)
                .background(Theme.surface, in: .rect(cornerRadius: 12, style: .continuous))
                .padding(.trailing, close == nil ? 22 : 0).padding(.bottom, close == nil ? 22 : 0)
        }
        .scrollBounceBehavior(.basedOnSize)
        // In the panel, opening a project would flash the scroll bar while the list grows to fit it.
        .scrollIndicators(close == nil || tall ? .automatic : .never)
        // What scrolls past the end is cut in the shape of the card.
        .clipShape(.rect(cornerRadius: close == nil ? 0 : 12, style: .continuous))
        .padding(.trailing, close == nil ? -22 : 0)
    }

    private func known(_ repo: String) -> Project? { model.catalog.projects.first { $0.id == repo.lowercased() } }

    // MARK: - Within reach

    private var reach: some View {
        let catalog = model.catalog
        let found = Catalog.search(catalog.projects, text: search, owner: owner)
        // Without a list, a link can still be tried.
        let blank = catalog.projects.isEmpty && !catalog.loading
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                searchField(found)
                if catalog.owners.count > 1 { ownerMenu }
                refresh
            }
            if model.follows.count >= Follow.limit {
                SettingsNote("Você chegou a \(Follow.limit) projetos, o máximo. Tire um para pôr outro.")
            }
            if let error = catalog.error {
                let notice = Notice.catalog(error)
                SettingsGroup {
                    SettingsRow(notice.title, detail: notice.detail) {
                        Button("Tentar de novo") { Task { await catalog.load(force: true) } }
                    }
                }
            }
            if let count = summary(found.count) { SettingsNote(count) }
            Group {
                if found.isEmpty {
                    nothing.frame(maxHeight: .infinity, alignment: .top)
                } else {
                    list {
                        ForEach(found) { row($0.name, project: $0, first: $0.id == found.first?.id) }
                    }
                }
            }
            // In the panel, a fixed height: it doesn't jump at each letter typed.
            .frame(height: close == nil ? nil : blank ? 90 : Self.height)
        }
    }

    private func searchField(_ found: [Project]) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.muted).accessibilityHidden(true)
            TextField("Buscar ou colar um link do GitHub", text: $search)
                .textFieldStyle(.plain).focused($searching).onSubmit { submit(found) }
                .onChange(of: search) { addError = nil }
            if !search.isEmpty {
                Button("Limpar a busca", systemImage: "xmark.circle.fill") { search = "" }
                    .labelStyle(.iconOnly).buttonStyle(LinkButton()).foregroundStyle(Theme.muted)
                    .transition(.opacity.combined(with: .scale(scale: 0.6)))
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: search.isEmpty)
        .font(.system(size: 12.5))
        .padding(.horizontal, 10).frame(height: PillButton.height)
        .background(Theme.paper.opacity(0.07), in: .capsule)
    }

    private static var height: Double { min(380, FitHeight.panel - 120) }

    private var ownerMenu: some View {
        Menu {
            Picker("Dono", selection: $owner) {
                Text("Todos os donos").tag(String?.none)
                ForEach(model.catalog.owners, id: \.self) { Text($0).tag(String?.some($0)) }
            }
            .pickerStyle(.inline).labelsHidden()
        } label: {
            HStack(spacing: 6) {
                Text(owner ?? "Todos").lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold))
            }
        }
        .menuStyle(.button).buttonStyle(PillButton()).menuIndicator(.hidden)
        .frame(maxWidth: 130).fixedSize(horizontal: owner == nil, vertical: false)
        .help("Mostrar só os projetos de um dono")
        .accessibilityLabel("Dono: \(owner ?? "todos")")
    }

    @ViewBuilder private var nothing: some View {
        if model.catalog.loading {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Buscando os seus projetos…").font(.system(size: 13)).foregroundStyle(Theme.muted)
            }
            .padding(12)
        } else if let name = Rules.repoName(search) {
            // Someone else's public project isn't on the list, but it can be followed all the same.
            SettingsGroup(note: addError) {
                SettingsRow(name, detail: "Não está entre os seus projetos. Dá para acompanhar se ele for público.") {
                    Button("Acompanhar") { add(name) }.disabled(adding || isFull)
                }
            }
        } else if model.catalog.error == nil {
            SettingsGroup {
                SettingsRow("Nenhum projeto encontrado", detail: "Se ele é de outra pessoa, cole o link do GitHub.")
            }
        }
    }

    private func summary(_ count: Int) -> String? {
        if model.catalog.truncated {
            return "Os \(model.catalog.projects.count) mais recentes. Faltou algum? Cole o link."
        }
        return count == 0 ? nil : count == 1 ? "1 projeto" : "\(count) projetos, do mais recente ao mais antigo"
    }

    private var refresh: some View {
        ZStack {
            if model.catalog.loading {
                ProgressView().controlSize(.small).accessibilityLabel("Buscando")
            } else {
                IconButton(title: "Buscar a lista de novo", symbol: "arrow.clockwise") {
                    Task { await model.catalog.load(force: true) }
                }
            }
        }
        .frame(width: 26, height: 26)
    }

    /// Return follows the only project found, or the one whose name was typed in full.
    private func submit(_ found: [Project]) {
        if found.count == 1 {
            if !isFull { model.setFollowing(found[0].name, true) }
        } else if found.isEmpty, let name = Rules.repoName(search) {
            add(name)
        }
    }

    private func add(_ name: String) {
        guard !adding, !isFull else { return }
        adding = true
        addError = nil
        Task {
            defer { adding = false }
            do {
                // GitHub answers with the current name, even if the link is an old one.
                let project = try await model.catalog.find(name)
                model.setFollowing(project.name, true)
                search = ""
                show(.followed)
            } catch { addError = (error as? FetchError ?? .unreachable).addingText }
        }
    }

    private var isFull: Bool { model.follows.count >= Follow.limit }

    // MARK: -

    private func row(_ repo: String, project: Project?, first: Bool) -> some View {
        ProjectRow(
            repo: repo, project: project, isFull: isFull, isFirst: first,
            expanded: Binding(get: { expanded == repo }, set: { expanded = $0 ? repo : nil }))
    }
}

/// A project with its switch. Once on, it opens to choose what to see and what to be told about.
private struct ProjectRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let repo: String, project: Project?
    let isFull: Bool, isFirst: Bool
    @Binding var expanded: Bool

    private var owner: String { repo.split(separator: "/").first.map(String.init) ?? "" }
    private var short: String { repo.split(separator: "/").last.map(String.init) ?? repo }

    var body: some View {
        let follow = model.follow(repo)
        VStack(alignment: .leading, spacing: 0) {
            if !isFirst { Hairline() }
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(short).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                        if project?.isPrivate == true {
                            Image(systemName: "lock.fill").font(.system(size: 9)).foregroundStyle(Theme.muted)
                                .accessibilityLabel("privado")
                        }
                    }
                    Text(details(follow)).font(.system(size: 11.5)).foregroundStyle(Theme.muted).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(repo)
                if follow != nil {
                    IconButton(title: "Escolher o que ver e avisar", symbol: "slider.horizontal.3", active: expanded) {
                        withAnimation(reduceMotion ? nil : Motion.change) { expanded.toggle() }
                    }
                    .accessibilityLabel("Escolher o que ver e avisar de \(short)")
                    .accessibilityValue(expanded ? "aberto" : "fechado")
                }
                ContrastSwitch(
                    title: "Acompanhar \(short)", isOn: Binding(get: { follow != nil }, set: { set($0) })
                )
                .disabled(follow == nil && isFull)
            }
            .padding(.vertical, 9)
            if let follow, expanded {
                TopicsView(follow: follow).padding(.bottom, 13)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -8)))
            }
        }
        // What is still arriving stays inside the row.
        .clipped()
    }

    private func set(_ on: Bool) {
        model.setFollowing(repo, on)
        if !on { expanded = false }
    }

    private func details(_ follow: Follow?) -> String {
        if let follow { return "\(owner) · \(follow.summary)" }
        guard let date = project?.pushedAt else { return owner }
        return "\(owner) · \(Words.ago(date, now: .now))"
    }
}

/// One line for each topic: leave it out, only see it in the panel, or be told about it as well.
private struct TopicsView: View {
    @Environment(AppModel.self) private var model
    let follow: Follow

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Topic.allCases, id: \.self) { topic in
                HStack(spacing: 8) {
                    Text(topic.title).font(.system(size: 12.5)).fixedSize()
                    Spacer(minLength: 8)
                    CapsuleChoice(
                        title: topic.title, choices: Level.allCases, selection: level(topic), label: \.title)
                }
            }
            small("Ver mostra no painel. Avisar também manda notificação.")
            // A choice that wouldn't work because of a general setting says so here, with the way to fix it.
            if wantsTeam, !model.notifyTeam {
                off("Os avisos da equipe estão desligados.") { model.notifyTeam = true }
            }
            if follow.notifies(.runs), !model.notifyStart, model.finishAlert == .never {
                off("Os avisos do CI estão desligados.") { model.finishAlert = .always }
            }
            if model.notifier.blocked, Topic.allCases.contains(where: follow.notifies) {
                off("O macOS ainda não liberou os avisos.", fix: "Liberar") { model.notifier.unblock() }
            }
            if model.follows.count > 1, model.follows.contains(where: { $0 != follow.copy(to: $0.repo) }) {
                Button("Usar em todos os projetos") { model.useEverywhere(follow) }
            }
        }
        .buttonStyle(PillButton())
        .padding(12)
        .background(Theme.surface, in: .rect(cornerRadius: 10, style: .continuous))
    }

    private func small(_ text: String) -> some View {
        Text(text).font(.system(size: 11.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
    }

    private var wantsTeam: Bool { [.commits, .pulls, .merges].contains { follow.notifies($0) } }

    private func level(_ topic: Topic) -> Binding<Level> {
        Binding(
            get: { follow[topic] },
            set: {
                var new = follow
                new[topic] = $0
                model.update(new)
            })
    }

    private func off(_ text: String, fix: String = "Ligar", act: @escaping () -> Void) -> some View {
        HStack {
            small(text)
            Spacer(minLength: 8)
            Button(fix, action: act)
        }
    }
}

extension Topic {
    fileprivate var title: String {
        switch self {
        case .commits: "Commits e branches"
        case .pulls: "Pull requests"
        case .merges: "Merges"
        case .runs: "CI"
        }
    }
    fileprivate var word: String {
        switch self {
        case .commits: "commits"
        case .pulls: "PRs"
        case .merges: "merges"
        case .runs: "CI"
        }
    }
}

extension Level {
    fileprivate var title: String {
        switch self {
        case .hidden: "Não"
        case .shown: "Ver"
        case .notified: "Avisar"
        }
    }
}

extension Follow {
    /// In a few words, what the person gets from this project.
    fileprivate var summary: String {
        let told = Topic.allCases.filter(notifies)
        if told.count == Topic.allCases.count { return "avisa tudo" }
        if !told.isEmpty {
            return "avisa \(told.map(\.word).formatted(.list(type: .and).locale(Locale(identifier: "pt_BR"))))"
        }
        return Topic.allCases.contains(where: sees) ? "só no painel" : "nada marcado"
    }
}

/// The title of a page, with the way back.
private struct PageTitle: View {
    let text: String, close: () -> Void
    init(_ text: String, close: @escaping () -> Void) {
        self.text = text
        self.close = close
    }

    var body: some View {
        HStack {
            Button("Voltar", systemImage: "chevron.left", action: close)
            Spacer()
            Text(text).font(.headline).accessibilityAddTraits(.isHeader)
            Spacer()
            Button("Voltar", systemImage: "chevron.left") {}.hidden()
        }
        .buttonStyle(PillButton(weight: .quiet))
        // The text lines up with the list, not the button's capsule.
        .padding(.horizontal, -9)
    }
}
