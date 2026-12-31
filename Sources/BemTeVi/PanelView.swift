import BirdCore
import SwiftUI

struct PanelView: View {
    enum Page: String { case runs, projects, commits, usage, mac }
    static let width = 380.0

    #if DEBUG
    @State private var page = Page(rawValue: UserDefaults.standard.string(forKey: "page") ?? "") ?? .runs
    #else
    @State private var page = Page.runs
    #endif

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .top) {
            switch page {
            case .runs:
                RunsView(
                    choose: { turn(to: .projects) }, openCommits: { turn(to: .commits) },
                    openUsage: { turn(to: .usage) }, openMac: { turn(to: .mac) }
                )
                .transition(slide(from: -1))
            case .projects: ProjectsView(close: { turn(to: .runs) }).transition(slide(from: 1))
            case .commits: CommitsPage(close: { turn(to: .runs) }).transition(slide(from: 1))
            case .usage: UsagePage(close: { turn(to: .runs) }).transition(slide(from: 1))
            case .mac: LoadPage(close: { turn(to: .runs) }).transition(slide(from: 1))
            }
        }
        .frame(width: Self.width)
        .background(Sight { [load = model.load] in load.look($0) })
        .onDisappear { page = .runs }
    }

    private func turn(to next: Page) { withAnimation(Motion.change) { page = next } }

    /// The other pages are to the right of the panel: each one leaves to its own side.
    private func slide(from side: Double) -> AnyTransition {
        if reduceMotion { return .opacity }
        // The one leaving fades first, or for a moment the two texts would be read as one.
        let fade = AnyTransition.asymmetric(
            insertion: .opacity.animation(.easeOut(duration: 0.18).delay(0.07)),
            removal: .opacity.animation(.easeOut(duration: 0.08)))
        return fade.combined(with: .offset(x: side * 40))
    }
}

private struct RunsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let choose: () -> Void, openCommits: () -> Void, openUsage: () -> Void, openMac: () -> Void
    /// The item showing its details. One at a time, so the list doesn't get lost.
    #if DEBUG
    @State private var expanded = UserDefaults.standard.string(forKey: "open")
    #else
    @State private var expanded: String?
    #endif

    var body: some View {
        let monitor = model.monitor
        VStack(alignment: .leading, spacing: 0) {
            header
            // The header and footer stay in sight, however long the list is.
            FitHeight(limit: FitHeight.panel) {
                ScrollViewReader { scroll in
                    ScrollView { list.measured { tall = $0 > FitHeight.panel } }
                        .scrollBounceBehavior(.basedOnSize)
                        // Something opening would flash the scroll bar while the panel grows to fit it.
                        .slimScrollBar(shown: tall)
                        .onChange(of: expanded) { reveal(in: scroll) }
                }
            }
            Divider()
            footer
        }
        .animation(reduceMotion ? nil : Motion.change, value: monitor.active.map(\.id))
        .animation(reduceMotion ? nil : Motion.change, value: monitor.finished.first?.id)
        .animation(reduceMotion ? nil : Motion.change, value: model.team.events.first?.id)
        .onDisappear { expanded = nil }
    }

    /// Brings what has just opened into sight, once it has its height.
    private func reveal(in scroll: ScrollViewProxy) {
        guard let expanded else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) { scroll.scrollTo(expanded) }
        }
    }

    private func isOpen(_ id: String) -> Binding<Bool> {
        Binding(get: { expanded == id }, set: { expanded = $0 ? id : nil })
    }

    @State private var refreshes = 0
    @State private var tall = false

    private var list: some View {
        let monitor = model.monitor
        return VStack(alignment: .leading, spacing: 0) {
            if model.follows.isEmpty {
                StartView(choose: choose)
            } else if let notice = model.notice {
                NoticeView(notice: notice).transition(.blurReplace)
            }
            if model.isHot { HeatNotice().transition(.blurReplace) }
            if let task = model.load.pausedTask { PausedNotice(task: task).transition(.blurReplace) }
            if let low = model.usage.low { LowLimitNotice(low: low).transition(.blurReplace) }

            if model.commits.isShown, !model.follows.isEmpty { CommitsSection(openDetails: openCommits) }

            let news = Array(Team.digest(model.team.events).reversed())
            if !news.isEmpty { TeamSection(events: news, isOpen: isOpen) }

            let active = monitor.active
            if !active.isEmpty {
                SectionTitle(model.notice?.blind == true ? "Estava rodando na última leitura" : "Rodando e na fila")
                ForEach(active.prefix(Monitor.activeLimit)) { run in
                    ActiveRow(
                        run: run, progress: monitor.progress[run.id], live: model.notice?.blind != true,
                        isOpen: isOpen(run.id)
                    )
                    .transition(.blurReplace)
                }
                if active.count > Monitor.activeLimit {
                    Text("e mais \(active.count - Monitor.activeLimit)")
                        .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 14)
                }
            }

            if !model.usage.shown.isEmpty { UsageSection(openDetails: openUsage) }

            if model.load.isOn { LoadSection(openDetails: openMac) }

            let finished = monitor.finished.prefix(Monitor.recentLimit)
            if !finished.isEmpty {
                SectionTitle("Últimas terminadas")
                ForEach(finished) { run in
                    FinishedRow(run: run, progress: monitor.progress[run.id], isOpen: isOpen(run.id))
                        .transition(.blurReplace)
                }
            }
        }
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var header: some View {
        HStack(spacing: 12) {
            BirdView()
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).contentTransition(.numericText())
                if let read = model.lastRead {
                    Text("Lido às \(Words.clock(read))").font(.caption).foregroundStyle(.secondary)
                        .monospacedDigit().contentTransition(.numericText())
                }
            }
            Spacer()
        }
        .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 4)
    }

    private var title: String {
        switch model.monitor.icon {
        case _ where model.follows.isEmpty: "Vamos começar"
        case _ where model.monitor.repos.isEmpty:
            model.notice?.blind == true
                ? "Situação desconhecida" : model.lastRead == nil ? "Lendo o GitHub…" : "De olho na equipe"
        case .loading: "Lendo o GitHub…"
        case .unknown: "Situação desconhecida"
        case .idle, .failed: "Nada rodando"
        case .busy(let count):
            {
                let running = model.monitor.active.count(where: \.isRunning)
                return Words.load(running: running, queued: count - running)
            }()
        }
    }

    private var footer: some View {
        HStack(spacing: 2) {
            Button {
                refreshes += 1
                model.monitor.refresh()
                model.team.refresh()
                model.commitsMonitor.refresh()
                model.usage.refresh()
                model.load.refresh()
            } label: {
                Label {
                    Text("Atualizar")
                } icon: {
                    // One turn for each click.
                    Image(systemName: "arrow.clockwise").rotationEffect(.degrees(Double(refreshes) * 360))
                        .animation(reduceMotion ? nil : .smooth(duration: 0.7), value: refreshes)
                }
            }
            .disabled(model.follows.isEmpty)
            // Five names don't fit, so the two symbols everyone knows go without theirs.
            .buttonStyle(PillButton(weight: .quiet, onlyIcon: true)).help("Atualizar").accessibilityLabel("Atualizar")
            Button("Projetos", systemImage: "folder") { choose() }
            Button("Análises", systemImage: "chart.bar.xaxis") { model.openAnalytics() }
            Spacer()
            Button("Ajustes", systemImage: "gearshape") { model.openSettings() }
                .buttonStyle(PillButton(weight: .quiet, onlyIcon: true)).help("Ajustes").accessibilityLabel("Ajustes")
            Button("Sair") { NSApp.terminate(nil) }
        }
        .buttonStyle(PillButton(weight: .quiet))
        // The text of the first button lines up with the rows, not its capsule.
        .padding(.horizontal, 7).padding(.vertical, 7)
    }
}

extension View {
    /// Tells the height it has, now and when it changes.
    func measured(_ act: @escaping (Double) -> Void) -> some View {
        onGeometryChange(for: Double.self) {
            $0.size.height
        } action: {
            act($0)
        }
    }
}

/// Gives the content the height it asks for, up to a limit.
struct FitHeight: Layout {
    let limit: Double

    /// Room for the panel on this screen, minus what stays fixed around the content.
    @MainActor static var panel: Double { max(240, (NSScreen.main?.visibleFrame.height ?? 800) * 0.75) }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let view = subviews.first else { return .zero }
        let ideal = view.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: proposal.width ?? ideal.width, height: min(ideal.height, limit))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// The first time the app opens: there is no project to follow yet.
private struct StartView: View {
    let choose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Escolha quais projetos acompanhar. Quando um colega subir algo neles, o bem-te-vi canta.")
            Text("O app usa a conta do GitHub que já está no seu Terminal, pelo programa gh.").font(.callout)
                .foregroundStyle(.secondary)
            Button("Escolher projetos", action: choose).buttonStyle(PillButton(weight: .strong))
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 14).padding(.vertical, 8)
    }
}

/// What the team pushed last: the latest few, or everything the app remembers.
private struct TeamSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Newest first.
    let events: [TeamEvent]
    let isOpen: (String) -> Binding<Bool>
    #if DEBUG
    @State private var all = UserDefaults.standard.bool(forKey: "all")
    #else
    @State private var all = false
    #endif
    @State private var who: String?

    private var people: [String] { Set(events.map(\.who)).sorted { $0.lowercased() < $1.lowercased() } }
    private var shown: [TeamEvent] {
        guard all else { return Array(events.prefix(Team.shown)) }
        // Whoever was picked may have left the list.
        return who.map { who in events.contains { $0.who == who } ? events.filter { $0.who == who } : events } ?? events
    }

    var body: some View {
        SectionTitle("Equipe")
        if all, people.count > 1 {
            Flow {
                chip("Todos", events.count, nil)
                ForEach(people, id: \.self) { name in chip(name, events.count { $0.who == name }, name) }
            }
            .padding(.horizontal, 14).padding(.vertical, 4)
            .transition(.opacity)
        }
        rows
        if events.count > Team.shown {
            Button {
                withAnimation(reduceMotion ? nil : Motion.change) {
                    all.toggle()
                    who = nil
                }
            } label: {
                Text(all ? "Mostrar menos" : "Ver mais \(events.count - Team.shown)")
            }
            .buttonStyle(RowLink())
            // The titles of the older ones are only asked for when someone wants to see them.
            .task(id: all) { if all { await model.team.loadTitles() } }
        }
    }

    private func chip(_ name: String, _ count: Int, _ value: String?) -> some View {
        Button("\(Words.short(name, 24)) \(count)") {
            withAnimation(reduceMotion ? nil : Motion.change) { who = value }
        }
        .buttonStyle(Chip(active: who == value))
        .accessibilityAddTraits(who == value ? .isSelected : [])
    }

    private var rows: some View {
        ForEach(shown) { event in
            let open = isOpen(event.id)
            RowButton(
                url: event.url, isOpen: open,
                label: "\(event.who) \(event.action), \(event.title ?? event.branch), \(event.shortRepo)",
                filled: false,
                clip: Clip.offers(event) ? { clip(event, onlyLink: $0) } : nil
            ) {
                Image(systemName: symbol(event.kind)).foregroundStyle(
                    event.kind == .merge ? .purple : event.kind == .pullRequest ? .green : .secondary)
            } content: {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(Text(event.who).fontWeight(.medium)) \(event.action)").lineLimit(1)
                    Spacer(minLength: 8)
                    TimelineView(.periodic(from: .now, by: 30)) { Text(Words.ago(event.date, now: $0.date)) }
                        .font(.callout).monospacedDigit().foregroundStyle(.secondary).fixedSize()
                }
                Text(title(of: event, open: open.wrappedValue)).font(.callout)
                    .lineLimit(open.wrappedValue ? 4 : 1)
                Text(event.shortRepo).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            } details: {
                EventDetailsView(event: event)
            }
            .id(event.id)
            .transition(.blurReplace)
        }
    }

    /// Only an open item says that it was translated, so a closed one keeps its own words.
    private func title(of event: TeamEvent, open: Bool) -> String {
        guard let title = event.title else { return event.branch }
        return open ? model.words(title, in: event.id) : title
    }

    private func clip(_ event: TeamEvent, onlyLink: Bool) -> String {
        if onlyLink { return Clip.link(event).absoluteString }
        guard case .ready(let details) = model.details.state(of: event) else { return Clip.note(event, nil) }
        return Clip.note(event, details)
    }

    private func symbol(_ kind: TeamEvent.Kind) -> String {
        switch kind {
        case .merge: "arrow.triangle.merge"
        case .pullRequest: "arrow.triangle.pull"
        case .branch: "arrow.triangle.branch"
        case .push, .forcePush: "arrow.up.circle"
        }
    }
}

struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 2)
            .accessibilityAddTraits(.isHeader)
    }
}

struct NoticeView: View {
    let notice: Notice
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: notice.symbol).foregroundStyle(.orange).frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(notice.title).fontWeight(.medium)
                Text(notice.detail).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(10)
        .background(.orange.opacity(0.12), in: .rect(cornerRadius: 8))
        .padding(.horizontal, 10).padding(.top, 6)
    }
}

/// How far a run is: solid for the steps that are done, breathing for the current one. Never full while it runs.
private struct ProgressRing: View {
    let progress: RunProgress?
    let breathes: Bool

    private var done: Double { progress?.drawn ?? 0 }
    private var next: Double {
        guard let progress, progress.total > 0 else { return 1 }
        guard progress.done < progress.total else { return done }
        return min(0.94, done + max(0.06, 1 / Double(progress.total)))
    }
    private let line = StrokeStyle(lineWidth: 2.2, lineCap: .round)

    var body: some View {
        Circle().stroke(style: line).opacity(0.25)
            // Over the circle, not beside it: a view of AppKit has a baseline of its own and would leave the title's line.
            .overlay { BreathingArc(from: done, to: next, line: line.lineWidth, breathes: breathes) }
            .overlay { Circle().trim(from: 0, to: done).stroke(style: line).rotationEffect(.degrees(-90)) }
            .animation(breathes ? .smooth(duration: 0.4) : nil, value: done)
            .foregroundStyle(.blue)
            .frame(width: 12, height: 12)
            .accessibilityHidden(true)
    }
}

/// A run under way: the current step and how far it is.
private struct ActiveRow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let run: Run
    let progress: RunProgress?
    /// False when the app has no news: the row stays still, so it doesn't pretend to follow along.
    let live: Bool
    @Binding var isOpen: Bool

    private var step: String { (run.isRunning ? progress?.step : nil) ?? run.statusText }
    private var tint: Color { run.isRunning ? .blue : .orange }

    var body: some View {
        RowButton(
            url: run.url, host: run.host, isOpen: $isOpen,
            label: "\(run.statusText), \(step), \(run.repo), \(run.branch), \(run.workflow)", filled: true
        ) {
            if run.isRunning {
                ProgressRing(progress: progress, breathes: live && !reduceMotion)
            } else {
                Image(systemName: run.isWaitingApproval ? "hand.raised.fill" : "clock.fill").foregroundStyle(tint)
            }
        } content: {
            RowTitle(run: run) {
                TimelineView(.periodic(from: .now, by: 1)) {
                    Text(Words.duration($0.date.timeIntervalSince(run.startedAt)))
                }
            }
            Text(run.branch).font(.callout).lineLimit(isOpen ? 3 : 1).truncationMode(.middle)
            HStack(alignment: .firstTextBaseline) {
                Text(step).fontWeight(.semibold).lineLimit(1).contentTransition(.opacity)
                Spacer(minLength: 8)
                if run.isRunning, let progress, progress.total > 0 {
                    Text("\(progress.done) de \(progress.total) etapas").monospacedDigit().foregroundStyle(.secondary)
                        .contentTransition(.numericText()).fixedSize()
                }
            }
            .font(.caption).padding(.top, 4)
            // Woodpecker doesn't tell how far it is: a bar would be a guess.
            if run.isRunning, run.host == .github {
                ProgressView(value: progress?.drawn ?? 0).progressViewStyle(.linear).tint(tint).controlSize(.small)
            }
            Text(([run.workflow] + run.places(progress)).joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
        } details: {
            RunDetailsView(run: run, progress: progress)
        }
        .animation(reduceMotion ? nil : .smooth, value: progress)
    }
}

extension Run {
    /// Where it runs: GitHub's machines have a name.
    fileprivate func places(_ progress: RunProgress?) -> [String] {
        host == .woodpecker ? ["Woodpecker"] : progress?.machines ?? []
    }
}

private struct FinishedRow: View {
    let run: Run, progress: RunProgress?
    @Binding var isOpen: Bool

    var body: some View {
        RowButton(
            url: run.url, host: run.host, isOpen: $isOpen,
            label: "\(run.statusText), \(run.repo), \(run.branch), \(run.workflow)", filled: false
        ) {
            Image(systemName: symbol).foregroundStyle(color)
        } content: {
            RowTitle(run: run) {
                TimelineView(.periodic(from: .now, by: 30)) {
                    Text("\(Words.duration(run.duration)), \(Words.ago(run.updatedAt, now: $0.date))")
                }
            }
            Text(run.branch).font(.callout).lineLimit(isOpen ? 3 : 1).truncationMode(.middle)
            Text(([run.statusText, run.workflow] + run.places(progress)).joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
        } details: {
            RunDetailsView(run: run, progress: progress)
        }
    }

    private var symbol: String {
        switch run.outcome {
        case .success: "checkmark.circle.fill"
        case .failure: "xmark.octagon.fill"
        case .cancelled: "slash.circle"
        case .other: "minus.circle"
        }
    }

    private var color: Color {
        switch run.outcome {
        case .success: .green
        case .failure: .red
        case .cancelled, .other: .secondary
        }
    }
}

private struct RowTitle<Time: View>: View {
    let run: Run
    @ViewBuilder let time: Time

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(run.repo.split(separator: "/").last ?? "").fontWeight(.medium).lineLimit(1)
            Spacer(minLength: 8)
            time.font(.callout).monospacedDigit().foregroundStyle(.secondary).fixedSize()
        }
    }
}

/// The whole row is a button that opens the details in place. GitHub is one more click away.
private struct RowButton<Icon: View, Content: View, Details: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let url: URL
    var host = Run.Host.github
    @Binding var isOpen: Bool
    let label: String
    let filled: Bool
    /// The text to copy, or only the link. Nil when there is nothing worth passing on.
    var clip: ((_ onlyLink: Bool) -> String)?
    @ViewBuilder let icon: Icon
    @ViewBuilder let content: Content
    @ViewBuilder let details: Details
    @State private var hover = false
    private var place: String { host == .github ? "no GitHub" : "no Woodpecker" }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: click) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    icon.frame(width: 18)
                    VStack(alignment: .leading, spacing: 2) { content }
                    Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                        .foregroundStyle(hover || isOpen ? .secondary : .quaternary)
                }
                .padding(.horizontal, 8).padding(.vertical, filled ? 9 : 5)
                .contentShape(.rect)
            }
            .buttonStyle(RowPress())
            .help(isOpen ? "Fechar os detalhes" : "Ver os detalhes. Com ⌘, abre \(place)")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityValue(isOpen ? "aberto" : "fechado")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, toggle)
            .accessibilityAction(named: "Abrir \(place)") { openRun(url) }
            if isOpen {
                VStack(alignment: .leading, spacing: 10) {
                    details
                    HStack(spacing: 8) {
                        Button {
                            openRun(url)
                        } label: {
                            Label {
                                Text("Abrir \(place)")
                            } icon: {
                                if host == .github { GitHubMark() } else { Image(systemName: "arrow.up.forward") }
                            }
                        }
                        if let clip { CopyButton(text: clip) }
                    }
                    .buttonStyle(PillButton())
                }
                .padding(.leading, 34).padding(.trailing, 12).padding(.top, 2).padding(.bottom, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -8)))
            }
        }
        .background(
            filled || isOpen
                ? AnyShapeStyle(hover && !isOpen ? .quaternary : .quinary)
                : hover ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear),
            in: .rect(cornerRadius: filled || isOpen ? 12 : 8, style: .continuous)
        )
        // What is still arriving stays inside the row.
        .clipShape(.rect(cornerRadius: filled || isOpen ? 12 : 8, style: .continuous))
        .padding(.horizontal, 6).padding(.vertical, filled || isOpen ? 2 : 0)
        .onHover { hover = $0 }
        .animation(Motion.hover, value: hover)
    }

    private func click() {
        if NSEvent.modifierFlags.contains(.command) { openRun(url) } else { toggle() }
    }

    private func toggle() { withAnimation(reduceMotion ? nil : Motion.change) { isOpen.toggle() } }
}

/// A whole row gives only a little: it is wide, and its text shouldn't jump.
private struct RowPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.pressed(configuration.isPressed, to: 0.985)
    }
}
