import BirdCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    let close: () -> Void
    @State private var newRepo = ""
    @State private var repoError: String?
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button("Voltar", systemImage: "chevron.left", action: close).buttonStyle(.borderless)
                Spacer()
                Text("Ajustes").font(.headline)
                Spacer()
                Button("Voltar", systemImage: "chevron.left") {}.buttonStyle(.borderless).hidden()
            }
            // A long list of repositories scrolls; the way back stays in sight.
            FitHeight(limit: FitHeight.panel) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        options
                        BarStylePicker(selection: Bindable(model).barStyle)
                        repositories
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .padding(14)
        .task { await model.notifier.check() }
    }

    private var options: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 6) {
            Toggle("Avisar quando alguém da equipe sobe algo", isOn: $model.notifyTeam)
            Group {
                HStack {
                    Toggle("Com o canto do bem-te-vi", isOn: $model.teamSound)
                    Spacer()
                    Button("Ouvir") { model.singer.perform(withSound: true) }.controlSize(.small)
                }
                Text(
                    model.notifier.blocked
                        ? "Fica em silêncio durante chamadas. Para respeitar o Foco, libere os avisos abaixo."
                        : "Fica em silêncio durante chamadas e com o Foco ligado."
                )
                .font(.caption).foregroundStyle(.secondary)
                Toggle("Também quando sou eu que subo", isOn: $model.includeMine)
            }
            .padding(.leading, 20).disabled(!model.notifyTeam)
            Toggle("Avisar quando uma execução começa", isOn: $model.notifyStart)
            Toggle("Avisar quando uma execução termina", isOn: $model.notifyFinish)
            if model.notifier.blocked {
                HStack {
                    Text("O macOS ainda não liberou os avisos.").font(.caption).foregroundStyle(.secondary)
                    Button("Liberar") { model.notifier.unblock() }.controlSize(.small)
                }
            }
            Toggle("Mostrar a etapa ao lado do ícone", isOn: $model.stepInBar)
            // A closure, not `set: setOpenAtLogin`: that form crashes the compiler in Xcode 16.
            Toggle("Abrir junto com o Mac", isOn: Binding(get: { openAtLogin }, set: { setOpenAtLogin($0) }))
            if let loginError { Text(loginError).font(.caption).foregroundStyle(.red) }
        }
    }

    private var repositories: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Repositórios").font(.caption.weight(.medium)).foregroundStyle(.secondary)
            ForEach(model.monitor.repos, id: \.self) { repo in
                HStack {
                    Text(repo).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("Remover \(repo)", systemImage: "minus.circle") {
                        model.setRepos(model.monitor.repos.filter { $0 != repo })
                    }
                    .labelStyle(.iconOnly).buttonStyle(.borderless).help("Remover da lista")
                }
            }
            HStack {
                TextField("dono/nome ou link do repositório", text: $newRepo).textFieldStyle(.roundedBorder)
                    .onSubmit(add)
                Button("Adicionar", action: add).disabled(newRepo.isEmpty)
            }
            .padding(.top, 4)
            if let repoError { Text(repoError).font(.caption).foregroundStyle(.red) }
        }
    }

    private func add() {
        guard let name = Rules.repoName(newRepo) else {
            repoError = "Use dono/nome ou o link do GitHub."
            return
        }
        guard !model.monitor.repos.contains(where: { $0.lowercased() == name.lowercased() }) else {
            repoError = "Esse repositório já está na lista."
            return
        }
        model.setRepos(model.monitor.repos + [name])
        newRepo = ""
        repoError = nil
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
