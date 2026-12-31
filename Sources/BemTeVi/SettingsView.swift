import BirdCore
import ServiceManagement
import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
    case general, alerts, projects, commits, usage, mac, icon, account
    var id: Self { self }

    var title: String {
        switch self {
        case .general: "Geral"
        case .alerts: "Avisos"
        case .projects: "Projetos"
        case .commits: "Commits"
        case .usage: "Uso de IA"
        case .mac: "Este Mac"
        case .icon: "Barra de menus"
        case .account: "Conta do GitHub"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .alerts: "bell"
        case .projects: "folder"
        case .commits: "chart.line.uptrend.xyaxis"
        case .usage: "sparkle"
        case .mac: "gauge.with.dots.needle.33percent"
        case .icon: "menubar.rectangle"
        case .account: "person.crop.circle"
        }
    }
}

/// The sections by name in a sidebar, and the open one beside it.
struct SettingsView: View {
    static let size = NSSize(width: 720, height: 560)
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            SettingsSidebar(tab: Bindable(model).settingsTab)
            VStack(alignment: .leading, spacing: 0) {
                Text(model.settingsTab.title)
                    .font(.system(size: 19, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, 22 + SettingsGroup<EmptyView>.inset)
                    .padding(.top, 16).padding(.bottom, 14)
                // On top of each other while one gives way to the next.
                ZStack(alignment: .topLeading) {
                    if model.settingsTab == .projects {
                        // It scrolls by itself: the search stays in sight above the list.
                        ProjectsView().padding(.horizontal, 22).transition(arriving)
                    } else {
                        page.transition(arriving)
                    }
                }
                .animation(Motion.change, value: model.settingsTab)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Theme.ink)
        .foregroundStyle(Theme.paper)
        .tint(Theme.paper)
        .task { await model.notifier.check() }
        // The person may be coming back from System Settings.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await model.notifier.check() }
        }
    }

    /// The next section comes up into place. The one before it leaves at once, so their texts never mix.
    private var arriving: AnyTransition {
        .asymmetric(
            insertion: reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 8)), removal: .identity)
    }

    /// One size for every section: the window doesn't jump, and what doesn't fit scrolls.
    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                switch model.settingsTab {
                case .general: GeneralSettings()
                case .alerts: AlertSettings()
                case .commits: CommitsSettings()
                case .usage: UsageSettings()
                case .mac: LoadSettings()
                case .icon: BarSettings()
                case .account: AccountSettings()
                case .projects: EmptyView()
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(.horizontal, 22).padding(.bottom, 22)
        }
        .scrollBounceBehavior(.basedOnSize)
        .slimScrollBar()
        // Each section starts at the top.
        .id(model.settingsTab)
    }
}

/// The sections, under the window's buttons, and the version at the foot.
private struct SettingsSidebar: View {
    @Binding var tab: SettingsTab
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var space
    private static let home = "https://github.com/guimusk/bem-te-vi"

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(SettingsTab.allCases) { item in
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
            VStack(alignment: .leading, spacing: 4) {
                Text("Bem-te-vi \(version)").foregroundStyle(Theme.muted).textSelection(.enabled)
                link("Código-fonte no GitHub", "")
                link("Relatar um problema", "/issues/new/choose")
            }
            .font(.system(size: 11.5))
            .padding(.horizontal, 9)
        }
        .padding(.horizontal, 10)
        // Room for the window's buttons, which sit on top of the sidebar.
        .padding(.top, 52).padding(.bottom, 14)
        .frame(width: 192)
        .frame(maxHeight: .infinity)
        .background(Theme.sidebar)
    }

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "em desenvolvimento"
    }

    private func link(_ title: String, _ path: String) -> some View {
        Button(title) { if let url = URL(string: Self.home + path) { openRun(url) } }
            .buttonStyle(LinkButton()).accessibilityAddTraits(.isLink)
    }
}

/// A section's name. The background of the open one slides to the next.
struct SidebarButton: ButtonStyle {
    let active: Bool, space: Namespace.ID

    func makeBody(configuration: Configuration) -> some View {
        Row(active: active, space: space, label: configuration.label, down: configuration.isPressed)
    }

    private struct Row<Content: View>: View {
        let active: Bool, space: Namespace.ID, label: Content, down: Bool
        @State private var hovering = false
        private let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)

        var body: some View {
            label
                .padding(.horizontal, 9).frame(height: 32)
                .background {
                    if active {
                        shape.fill(Theme.paper.opacity(0.12)).matchedGeometryEffect(id: "open", in: space)
                    } else {
                        shape.fill(Theme.paper.opacity(down ? 0.1 : hovering ? 0.06 : 0))
                            .animation(Motion.hover, value: hovering)
                    }
                }
                .contentShape(shape).contentShape(.focusEffect, shape)
                .onHover { hovering = $0 }
                .pressed(down && !active, to: 0.98)
        }
    }
}

// MARK: - General

private struct GeneralSettings: View {
    @Environment(AppModel.self) private var model
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var asking = false

    var body: some View {
        @Bindable var model = model
        SettingsGroup("Aparência") {
            SettingsRow("Tema", detail: "Vale para o painel e para esta janela.") {
                CapsuleChoice(title: "Tema", choices: Look.allCases, selection: $model.look, label: \.title)
            }
        }
        SettingsGroup("Idioma") {
            SettingsSwitch(
                "Traduzir para o português",
                detail: "Quando você abre um item em inglês. Quem traduz é o próprio Mac: o texto não sai dele.",
                isOn: $model.translates)
        }
        SettingsGroup("Dock") {
            SettingsSwitch(
                "Mostrar no Dock",
                detail: "Abre o painel numa janela e conta as execuções.",
                isOn: $model.inDock)
        }
        SettingsGroup("Abertura", note: loginError) {
            // A closure, not `set: setOpenAtLogin`: that form crashes the compiler in Xcode 16.
            SettingsSwitch(
                "Abrir junto com o Mac", detail: "Ele começa quieto, sem abrir nenhuma janela.",
                isOn: Binding(get: { openAtLogin }, set: { setOpenAtLogin($0) }))
        }
        SettingsGroup("Recomeçar") {
            SettingsRow(
                "Restaurar os ajustes",
                detail: "Tema, tradução, avisos, gráfico, uso de IA e ícone voltam ao padrão. Seus projetos não mudam."
            ) {
                Button("Restaurar…") { asking = true }
            }
        }
        .confirmationDialog("Restaurar os ajustes?", isPresented: $asking) {
            Button("Restaurar", role: .destructive) { model.resetSettings() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text(
                "Tema, tradução, avisos, silêncio, gráfico, uso de IA e ícone voltam ao padrão. Ficam os projetos, o que você escolheu em cada um e os colegas da comparação."
            )
        }
    }

    private func setOpenAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = "O macOS não deixou mudar: \(error.localizedDescription)"
        }
        openAtLogin = SMAppService.mainApp.status == .enabled
    }
}

// MARK: - Alerts

private struct AlertSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        SettingsGroup {
            if model.notifier.blocked {
                SettingsRow(
                    "Os avisos estão bloqueados", detail: "O macOS precisa liberar antes de qualquer aviso aparecer."
                ) {
                    Button("Liberar") { model.notifier.unblock() }
                }
            } else {
                SettingsRow("Avisos liberados no macOS", detail: "Mande um de teste para ver como chega.") {
                    Button("Enviar teste") { model.testAlert() }
                }
            }
        }
        SettingsGroup("Equipe", note: "O que avisar de cada projeto você escolhe em Projetos.") {
            SettingsSwitch(
                "Avisar quando alguém sobe algo", detail: "Commits, pull requests e merges.", isOn: $model.notifyTeam)
            SettingsSwitch("Também quando sou eu", isOn: $model.includeMine).disabled(!model.notifyTeam)
        }
        SettingsGroup("CI") {
            SettingsSwitch("Avisar quando uma execução começa", isOn: $model.notifyStart)
            SettingsRow("Avisar quando termina") {
                CapsuleChoice(
                    title: "Avisar quando termina", choices: FinishAlert.allCases, selection: $model.finishAlert,
                    label: \.title)
            }
        }
        SettingsGroup("Sons", note: "Nunca dois ao mesmo tempo: se chegarem juntos, você ouve o mais importante.") {
            ForEach(Cue.allCases.reversed(), id: \.self) { CueRow(cue: $0) }
        }
        SettingsGroup(
            "Silêncio",
            note: "Em chamadas ele já fica mudo. O Foco do Mac esconde o aviso, mas não o som."
        ) {
            SettingsSwitch(
                "Sem som em um horário", detail: "Os avisos continuam aparecendo, só que mudos.",
                isOn: $model.quiet.isOn)
            if model.quiet.isOn {
                TimeRow("Começa às", minute: $model.quiet.from)
                TimeRow("Termina às", minute: $model.quiet.to)
            }
        }
    }
}

/// One of the bird's sounds: what it is for, a way to hear it and its switch.
private struct CueRow: View {
    @Environment(AppModel.self) private var model
    let cue: Cue

    var body: some View {
        let isOn = Binding(
            get: { !model.muted.contains(cue) },
            set: { if $0 { model.muted.remove(cue) } else { model.muted.insert(cue) } })
        SettingsRow(cue.title, detail: isNotified ? cue.detail : "\(cue.detail). Este aviso está desligado.") {
            HStack(spacing: 10) {
                Button("Ouvir") { model.singer.perform(cue, withSound: true) }
                    .accessibilityLabel("Ouvir o som de \(cue.title)")
                ContrastSwitch(title: "Som de \(cue.title)", isOn: isOn).disabled(!isNotified)
            }
        }
    }

    /// Without the notification there is no sound either.
    private var isNotified: Bool {
        switch cue {
        case .commit, .pull, .merge: model.notifyTeam
        case .started: model.notifyStart
        case .passed: model.finishAlert.wants(.success)
        case .failed: model.finishAlert.wants(.failure)
        }
    }
}

extension Cue {
    fileprivate var title: String {
        switch self {
        case .started: "Execução começou"
        case .commit: "Commit"
        case .pull: "PR aberto"
        case .merge: "Merge"
        case .passed: "Execução passou"
        case .failed: "Execução falhou"
        }
    }
    fileprivate var detail: String {
        switch self {
        case .started: "Dois pezinhos pousam na telha"
        case .commit: "O canto do bem-te-vi"
        case .pull: "Um pica-pau bate na porta"
        case .merge: "Duas aves na mesma nota"
        case .passed: "O canto vai subindo"
        case .failed: "Um galho quebra e a nota cai"
        }
    }
}

/// A time of the day, picked from the half hours and kept in minutes since midnight.
private struct TimeRow: View {
    let title: String
    @Binding var minute: Int

    init(_ title: String, minute: Binding<Int>) {
        self.title = title
        _minute = minute
    }

    var body: some View {
        SettingsRow(title) {
            Picker(title, selection: $minute) {
                ForEach(QuietHours.choices(with: minute), id: \.self) { Text(QuietHours.clock($0)).tag($0) }
            }
            .labelsHidden()
        }
    }
}

extension FinishAlert {
    fileprivate var title: String {
        switch self {
        case .always: "Sempre"
        case .failures: "Só falhas"
        case .never: "Nunca"
        }
    }
}

// MARK: - Menu bar

private struct BarSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 7) {
            SettingsHeading("Quando o CI está rodando")
            BarStylePicker(selection: $model.barStyle)
        }
        SettingsGroup("Etapa", note: "Se a barra estiver cheia, o macOS pode esconder o ícone com o texto.") {
            SettingsSwitch(
                "Mostrar a etapa ao lado do ícone", detail: "Aparece quando há uma só execução.",
                isOn: $model.stepInBar)
        }
    }
}

// MARK: - Account

/// Whether the app reaches GitHub, as whom, how much of the hourly limit is left, and what it does with the access.
private struct AccountSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        SettingsGroup("Conexão", note: "Para trocar de conta, use gh auth login no Terminal.") {
            SettingsRow(status.title, detail: status.detail) {
                HStack(spacing: 10) {
                    if model.account == .checking { ProgressView().controlSize(.small) }
                    Button("Conferir") { Task { await model.checkAccount() } }
                        .disabled(model.account == .checking)
                        .accessibilityLabel("Conferir a conta de novo")
                }
            }
            if let rate = model.monitor.rate, rate.limit > 0 {
                SettingsRow(
                    "Leituras nesta hora",
                    detail: "Restam \(rate.remaining) de \(rate.limit). Renova às \(Words.clock(rate.reset))."
                ) {
                    Meter(
                        value: Double(rate.remaining) / Double(rate.limit),
                        color: Rules.isLow(rate, now: .now) ? .orange : Theme.paper)
                }
            }
        }
        .task { await model.checkAccount() }
        SettingsGroup("Privacidade") {
            SettingsRow("O app só lê", detail: "Pela rede, fala só com o GitHub e nunca escreve nada lá.")
            SettingsRow("O acesso nunca é salvo", detail: "Vem do gh e fica na memória enquanto o app está aberto.")
            SettingsRow("Tudo fica neste Mac", detail: "Seus projetos e ajustes não vão para nenhum servidor.")
            SettingsRow(
                "Deste Mac, só o que você ligar",
                detail: "Em Uso de IA, a contagem de tokens. O texto das conversas nunca é guardado.")
        }
    }

    private var status: (title: String, detail: String) {
        switch model.account {
        case .checking: return ("Conferindo…", "É o login que o gh já tem neste Mac.")
        case .ready(let login): return ("Conectado como \(login)", "É o login que o gh já tem neste Mac.")
        case .failed(let error):
            let notice = Notice.catalog(error)
            return (notice.title, notice.detail)
        }
    }
}

/// How much is left, as a bar. The numbers are in the text beside it.
private struct Meter: View {
    let value: Double, color: Color
    var body: some View {
        Capsule().fill(Theme.paper.opacity(0.15))
            .overlay(alignment: .leading) { Capsule().fill(color).frame(width: 96 * min(1, max(0, value))) }
            .frame(width: 96, height: 5)
            .clipShape(.capsule)
            .accessibilityHidden(true)
    }
}
