import BirdCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    let openProjects: () -> Void
    let close: () -> Void
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PageTitle("Ajustes", close: close)
            // On a small screen the options scroll; the way back stays in sight.
            FitHeight(limit: FitHeight.panel) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        projects
                        options
                        BarStylePicker(selection: Bindable(model).barStyle)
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

    private var projects: some View {
        Button(action: openProjects) {
            HStack(spacing: 10) {
                Image(systemName: "folder").foregroundStyle(.secondary).frame(width: 18)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Projetos").fontWeight(.medium)
                    Text("Quais acompanhar e o que avisar de cada um").font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Text("\(model.follows.count)").monospacedDigit().foregroundStyle(.secondary)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(10)
            .contentShape(.rect)
            .background(.quinary, in: .rect(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Projetos, \(model.follows.count) na lista")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, openProjects)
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

/// The title of a page, with the way back.
struct PageTitle: View {
    let text: String, close: () -> Void
    init(_ text: String, close: @escaping () -> Void) {
        self.text = text
        self.close = close
    }

    var body: some View {
        HStack {
            Button("Voltar", systemImage: "chevron.left", action: close).buttonStyle(.borderless)
            Spacer()
            Text(text).font(.headline).accessibilityAddTraits(.isHeader)
            Spacer()
            Button("Voltar", systemImage: "chevron.left") {}.buttonStyle(.borderless).hidden()
        }
    }
}
