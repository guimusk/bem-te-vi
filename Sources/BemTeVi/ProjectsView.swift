import BirdCore
import SwiftUI

/// Where the person picks the projects to follow, and what they want from each.
struct ProjectsView: View {
    private enum Tab: String { case followed, reach }

    @Environment(AppModel.self) private var model
    let close: () -> Void
    @State private var tab = Tab.reach
    @State private var search = ""
    @State private var owner: String?
    /// The project whose choices are open.
    @State private var expanded: String?
    /// The rows of the first tab. One that is unchecked stays there until the person leaves, so it can be undone.
    @State private var listed: [String] = []
    @State private var adding = false
    @State private var addError: String?
    @FocusState private var searching: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PageTitle("Projetos", close: close)
            Picker("Lista", selection: Binding(get: { tab }, set: { show($0) })) {
                Text("Acompanhando (\(model.follows.count))").tag(Tab.followed)
                Text("Ao seu alcance").tag(Tab.reach)
            }
            .pickerStyle(.segmented).labelsHidden()
            switch tab {
            case .followed: followed
            case .reach: reach
            }
        }
        .padding(14)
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
            VStack(alignment: .leading, spacing: 10) {
                Text("Você ainda não acompanha nenhum projeto.").foregroundStyle(.secondary)
                Button("Escolher projetos") { show(.reach) }.buttonStyle(.borderedProminent)
            }
            .padding(.vertical, 8)
        } else {
            FitHeight(limit: Self.height) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(listed, id: \.self) { repo in row(repo, project: known(repo)) }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
    }

    private func known(_ repo: String) -> Project? { model.catalog.projects.first { $0.id == repo.lowercased() } }

    // MARK: - Within reach

    private var reach: some View {
        let catalog = model.catalog
        let found = Catalog.search(catalog.projects, text: search, owner: owner)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TextField("Buscar ou colar um link do GitHub", text: $search)
                    .textFieldStyle(.roundedBorder).focused($searching).onSubmit { submit(found) }
                    .onChange(of: search) { addError = nil }
                if catalog.owners.count > 1 { ownerMenu }
            }
            if model.follows.count >= Follow.limit {
                caption("Você chegou a \(Follow.limit) projetos, o máximo. Tire um para pôr outro.")
            }
            if let error = catalog.error {
                NoticeView(notice: .catalog(error)).padding(.horizontal, -10)
                Button("Tentar de novo") { Task { await catalog.load(force: true) } }.controlSize(.small)
            }
            // Without a list, a link can still be tried.
            let blank = catalog.projects.isEmpty && !catalog.loading
            // A fixed height, so the panel doesn't jump at each letter typed.
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if found.isEmpty { nothing }
                    ForEach(found) { project in row(project.name, project: project) }
                }
            }
            .frame(height: blank ? 90 : Self.height)
            if !blank { footer(found.count) }
        }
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
            Text(owner ?? "Todos").lineLimit(1)
        }
        .frame(maxWidth: 110).fixedSize(horizontal: owner == nil, vertical: false)
        .help("Mostrar só os projetos de um dono")
        .accessibilityLabel("Dono: \(owner ?? "todos")")
    }

    @ViewBuilder private var nothing: some View {
        if model.catalog.loading {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Buscando os seus projetos…").foregroundStyle(.secondary)
            }
            .padding(.vertical, 8)
        } else if let name = Rules.repoName(search) {
            // Someone else's public project isn't on the list, but it can be followed all the same.
            VStack(alignment: .leading, spacing: 8) {
                Text(name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                caption("Não está entre os seus projetos, mas dá para acompanhar se ele for público.")
                Button("Acompanhar este projeto") { add(name) }.disabled(adding || isFull)
                if let addError { Text(addError).font(.caption).foregroundStyle(.red) }
            }
            .padding(.vertical, 8)
        } else if model.catalog.error == nil {
            VStack(alignment: .leading, spacing: 4) {
                Text("Nenhum projeto encontrado.")
                caption("Se ele é de outra pessoa, cole o link do GitHub.")
            }
            .padding(.vertical, 8)
        }
    }

    private func footer(_ count: Int) -> some View {
        HStack(spacing: 8) {
            if model.catalog.truncated {
                caption("Os \(model.catalog.projects.count) mais recentes. Faltou algum? Cole o link.")
            } else if count > 0 {
                caption(count == 1 ? "1 projeto" : "\(count) projetos, do mais recente ao mais antigo")
            }
            Spacer(minLength: 8)
            if model.catalog.loading {
                ProgressView().controlSize(.mini).accessibilityLabel("Buscando")
            } else {
                Button("Buscar de novo", systemImage: "arrow.clockwise") {
                    Task { await model.catalog.load(force: true) }
                }
                .labelStyle(.iconOnly).buttonStyle(.borderless).help("Buscar a lista de novo")
            }
        }
        .frame(height: 16)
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

    private func row(_ repo: String, project: Project?) -> some View {
        ProjectRow(
            repo: repo, project: project, isFull: isFull,
            expanded: Binding(get: { expanded == repo }, set: { expanded = $0 ? repo : nil }))
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

/// A project with its checkbox. Once checked, it opens to choose what to see and what to be told about.
private struct ProjectRow: View {
    @Environment(AppModel.self) private var model
    let repo: String, project: Project?
    let isFull: Bool
    @Binding var expanded: Bool
    @State private var hover = false

    private var owner: String { repo.split(separator: "/").first.map(String.init) ?? "" }
    private var short: String { repo.split(separator: "/").last.map(String.init) ?? repo }

    var body: some View {
        let follow = model.follow(repo)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Toggle(isOn: Binding(get: { follow != nil }, set: { set($0) })) {
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            Text(short).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                            if project?.isPrivate == true {
                                Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.tertiary)
                                    .accessibilityLabel("privado")
                            }
                        }
                        Text(details(follow)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .padding(.leading, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                }
                .toggleStyle(.checkbox)
                .disabled(follow == nil && isFull)
                if follow != nil {
                    Button("Escolher o que ver e avisar", systemImage: "slider.horizontal.3") { expanded.toggle() }
                        .labelStyle(.iconOnly).buttonStyle(.borderless)
                        .foregroundStyle(expanded ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                        .help("Escolher o que ver e avisar")
                        .accessibilityLabel("Escolher o que ver e avisar de \(short)")
                        .accessibilityValue(expanded ? "aberto" : "fechado")
                }
            }
            if let follow, expanded { TopicsView(follow: follow) }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(
            expanded && follow != nil
                ? AnyShapeStyle(.quinary) : hover ? AnyShapeStyle(.quinary) : AnyShapeStyle(.clear),
            in: .rect(cornerRadius: 8, style: .continuous)
        )
        .onHover { hover = $0 }
        .help(repo)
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
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Topic.allCases, id: \.self) { topic in
                HStack(spacing: 8) {
                    Text(topic.title)
                    Spacer(minLength: 8)
                    Picker(topic.title, selection: level(topic)) {
                        ForEach(Level.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
            }
            Text("Ver mostra no painel. Avisar também manda notificação.").font(.caption).foregroundStyle(.secondary)
            // A choice that wouldn't work because of a general setting says so here, with the way to fix it.
            if wantsTeam, !model.notifyTeam {
                off("Os avisos da equipe estão desligados.") { model.notifyTeam = true }
            }
            if follow.notifies(.runs), !model.notifyStart, !model.notifyFinish {
                off("Os avisos do CI estão desligados.") { model.notifyFinish = true }
            }
            if model.notifier.blocked, Topic.allCases.contains(where: follow.notifies) {
                off("O macOS ainda não liberou os avisos.", fix: "Liberar") { model.notifier.unblock() }
            }
            if model.follows.count > 1, model.follows.contains(where: { $0 != follow.copy(to: $0.repo) }) {
                Button("Usar em todos os projetos") { model.useEverywhere(follow) }.controlSize(.small)
            }
        }
        .controlSize(.small)
        .padding(.leading, 24)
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
            Text(text).font(.caption).foregroundStyle(.secondary)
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
