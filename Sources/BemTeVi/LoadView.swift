import AppKit
import BirdCore
import SwiftUI

/// How the Mac is and who weighs the most, in the panel.
struct LoadSection: View {
    @Environment(AppModel.self) private var model
    let openDetails: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle("Este Mac")
            if let board = model.load.board {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Processador")
                        Spacer(minLength: 8)
                        Text(Words.load(board.load)).foregroundStyle(.secondary).contentTransition(.numericText())
                    }
                    LoadBar(load: board.load)
                    Text(small(board)).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                .monospacedDigit()
                .padding(.horizontal, 14).padding(.vertical, 5)
                .accessibilityElement(children: .combine)
                Button(action: openDetails) {
                    HStack {
                        Text("Quem pesa")
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                    }
                }
                .buttonStyle(RowLink())
            } else {
                Text("Lendo…").foregroundStyle(.secondary).padding(.horizontal, 14).padding(.vertical, 5)
            }
        }
    }

    private func small(_ board: MacBoard) -> String {
        let heat = "calor \(model.load.heat.words.lowercased())"
        if let paused = model.load.pausedTask { return "\(paused.name): pausado · \(heat)" }
        if let slowed = board.tasks.first(where: \.isSlowed) { return "\(slowed.name): desacelerado · \(heat)" }
        guard let top = board.heaviest else { return "Nada pesando · \(heat)" }
        return "\(top.name): \(Words.load(top.load)) · \(heat)"
    }
}

private struct LoadBar: View {
    let load: Double
    var body: some View {
        GeometryReader { room in
            ZStack(alignment: .leading) {
                Capsule().fill(Tone.steps[0])
                Capsule().fill(Tone.gold).frame(width: max(5, room.size.width * min(load, 100) / 100))
            }
        }
        .frame(height: 5)
        .accessibilityHidden(true)
    }
}

/// The page behind it: the three numbers, and each task with what can be done about it.
struct LoadPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let close: () -> Void
    @State private var order = MacBoard.Order.load
    @State private var tall = false
    #if DEBUG
    @State private var expanded = UserDefaults.standard.string(forKey: "open")
    #else
    @State private var expanded: String?
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageTitle("Este Mac", close: close).padding(14)
            FitHeight(limit: FitHeight.panel) {
                ScrollView {
                    content.padding(.bottom, 14).measured { tall = $0 > FitHeight.panel }
                }
                .scrollBounceBehavior(.basedOnSize)
                .slimScrollBar(shown: tall)
            }
        }
    }

    @ViewBuilder private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !model.load.isOn {
                Text("A leitura está desligada em Ajustes, Este Mac.").foregroundStyle(.secondary)
                    .padding(.horizontal, 14)
            } else if let board = model.load.board {
                numbers(board).padding(.horizontal, 14).padding(.bottom, 6)
                HStack {
                    SectionTitle("Quem pesa")
                    Spacer()
                    CapsuleChoice(title: "Ordem", choices: MacBoard.Order.allCases, selection: $order) {
                        $0 == .load ? "Processador" : "Memória"
                    }
                    .padding(.trailing, 14).padding(.top, 8)
                }
                .padding(.bottom, 4)
                let lines = board.lines(by: order)
                ForEach(lines.tasks) { task in
                    TaskRow(
                        task: task, order: order,
                        isOpen: Binding(get: { expanded == task.id }, set: { expanded = $0 ? task.id : nil }))
                }
                if lines.count > 0 {
                    PlainRow(
                        symbol: "ellipsis",
                        name: lines.count == 1 ? "Outro programa" : "Outros \(lines.count) programas",
                        detail: "Pesam pouco", load: lines.load)
                }
                PlainRow(
                    symbol: "apple.logo", name: "macOS", detail: "Sistema e serviços. O app nunca mexe neles.",
                    load: board.system)
                Text("Atualiza só com o painel aberto.").font(.caption).foregroundStyle(.secondary)
                    .padding(.horizontal, 14).padding(.top, 8)
            } else {
                Text("Lendo…").foregroundStyle(.secondary).padding(.horizontal, 14)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(reduceMotion ? nil : Motion.change, value: order)
    }

    private func numbers(_ board: MacBoard) -> some View {
        let load = model.load
        return HStack(alignment: .top, spacing: 8) {
            Number(name: "Processador", value: Words.load(board.load))
            Number(name: "Memória", value: load.memory.words, tone: load.memory.tone)
            Number(name: "Calor", value: load.heat.words, tone: load.heat.tone)
        }
    }

    private struct Number: View {
        let name: String, value: String
        var tone: Color?
        var body: some View {
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.system(size: 17, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(tone ?? Theme.paper).lineLimit(1).minimumScaleFactor(0.7)
                    .contentTransition(.numericText())
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: .rect(cornerRadius: 10, style: .continuous))
            .accessibilityElement(children: .combine)
        }
    }
}

/// Name and number of a task. A click shows what it uses and the button.
private struct TaskRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let task: MacTask, order: MacBoard.Order
    @Binding var isOpen: Bool
    @State private var hover = false
    /// Pausing asks first, right here.
    #if DEBUG
    @State private var asking = UserDefaults.standard.bool(forKey: "asking")
    #else
    @State private var asking = false
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                asking = false
                withAnimation(reduceMotion ? nil : Motion.change) { isOpen.toggle() }
            } label: {
                LoadLine(name: task.name, detail: detail, hold: task.hold, number: number) {
                    TaskIcon(kind: task.kind)
                } end: {
                    Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                        .foregroundStyle(hover || isOpen ? .secondary : .quaternary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(task.name), \(number)")
            .accessibilityValue(isOpen ? "aberto" : "fechado")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { isOpen.toggle() }
            if isOpen {
                VStack(alignment: .leading, spacing: 9) {
                    Text(about).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) { actions }
                }
                .buttonStyle(PillButton())
                .padding(.leading, 34).padding(.trailing, 12).padding(.bottom, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .transition(.opacity)
            }
        }
        .background(
            isOpen ? AnyShapeStyle(.quinary) : hover ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear),
            in: .rect(cornerRadius: isOpen ? 12 : 8, style: .continuous)
        )
        .clipShape(.rect(cornerRadius: isOpen ? 12 : 8, style: .continuous))
        .padding(.horizontal, 6).padding(.vertical, isOpen ? 2 : 0)
        .onHover { hover = $0 }
        .animation(Motion.hover, value: hover)
    }

    private var mayPause: Bool { model.pausesTasks && model.slowsTasks && task.canPause }

    @ViewBuilder private var actions: some View {
        if task.isPaused {
            Button("Continuar", systemImage: "play.fill") { model.load.restore(task) }
        } else if asking, mayPause {
            Button("Pausar agora", systemImage: "pause.fill") {
                asking = false
                model.load.pause(task)
            }
            .buttonStyle(PillButton(weight: .strong))
            Button("Cancelar") { ask(false) }.buttonStyle(PillButton(weight: .quiet))
        } else {
            if task.isSlowed {
                Button("Voltar ao normal", systemImage: "hare") { model.load.restore(task) }
            } else if task.kept == nil, model.slowsTasks {
                Button("Desacelerar", systemImage: "tortoise") { model.load.slow(task) }
            }
            if mayPause { Button("Pausar…", systemImage: "pause") { ask(true) } }
        }
    }

    private func ask(_ on: Bool) { withAnimation(reduceMotion ? nil : Motion.change) { asking = on } }

    /// What may go wrong, before it does.
    private var risk: String {
        let risk =
            task.kind == .work(.server)
            ? "O servidor não responde enquanto isso." : "O que tem tempo limite pode falhar na volta."
        return "Para na hora, até você continuar. \(risk) A aba do terminal dele espera junto."
    }

    private var number: String { order == .load ? Words.load(task.load) : Words.memory(task.memory) }
    private var detail: String {
        "\(task.detail) · \(order == .load ? Words.memory(task.memory) : Words.load(task.load))"
    }

    private var about: String {
        if model.load.refused == task.id { return "O macOS não deixou mexer neste." }
        if task.isPaused {
            return
                "Parado, mas ainda na memória. Continua de onde estava quando você quiser ou ao fechar o Bem-te-vi."
        }
        if asking, mayPause { return risk }
        if task.isSlowed {
            return
                "Continua trabalhando, só com o que os outros não usam. Volta ao normal quando você quiser ou ao fechar o Bem-te-vi."
        }
        switch task.kept {
        case .front: return "É o app que você está usando, então fica como está."
        case .listening: return "Está usando o microfone, então fica como está."
        case .agent: return "Ele fica como está. O que ele abriu aparece à parte e pode ser desacelerado."
        case .tool: return "É onde você trabalha, então fica como está."
        case .database: return "Guarda dados, então fica como está."
        case .copies: return "Está copiando arquivos, então fica como está."
        case .itself: return "É este app."
        case nil:
            return model.slowsTasks
                ? "Desacelerar deixa a vez para os outros. Nada se perde: ele só demora mais."
                : "Para poder desacelerar, mude em Ajustes, Este Mac."
        }
    }
}

private struct PlainRow: View {
    let symbol: String, name: String, detail: String, load: Double
    var body: some View {
        LoadLine(name: name, detail: detail, hold: nil, number: Words.load(load)) {
            Image(systemName: symbol).foregroundStyle(.secondary)
        } end: {
            Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).hidden()
        }
        .padding(.horizontal, 6)
        .accessibilityElement(children: .combine)
    }
}

private struct LoadLine<Icon: View, End: View>: View {
    let name: String, detail: String, hold: MacTask.Hold?, number: String
    @ViewBuilder let icon: Icon
    @ViewBuilder let end: End
    var body: some View {
        HStack(spacing: 8) {
            icon.frame(width: 18).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).lineLimit(1).truncationMode(.middle)
                HStack(spacing: 4) {
                    if let hold {
                        Image(systemName: hold == .paused ? "pause.fill" : "tortoise.fill")
                        Text(hold == .paused ? "Pausado ·" : "Desacelerado ·")
                    }
                    Text(detail).lineLimit(1).truncationMode(.tail)
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(number).fontWeight(.medium).contentTransition(.numericText()).fixedSize()
            end
        }
        .monospacedDigit()
        .padding(.horizontal, 8).padding(.vertical, 5)
    }
}

private struct TaskIcon: View {
    let kind: MacTask.Kind
    var body: some View {
        switch kind {
        case .app(let path): Image(nsImage: Self.icon(path)).resizable().frame(width: 18, height: 18)
        case .agent(let tool): ToolMark(tool: tool)
        case .work(.tests): symbol("checklist")
        case .work(.server): symbol("network")
        case .work(.build): symbol("hammer")
        case .simulator: symbol("iphone")
        case .database: symbol("cylinder.split.1x2")
        case .web: symbol("safari")
        case .program: symbol("terminal")
        }
    }
    private func symbol(_ name: String) -> some View { Image(systemName: name).foregroundStyle(.secondary) }

    /// Reading them from the disk on every number would be waste.
    private static var icons: [String: NSImage] = [:]
    private static func icon(_ path: String) -> NSImage {
        if let icon = icons[path] { return icon }
        let icon = NSWorkspace.shared.icon(forFile: path)
        icons[path] = icon
        return icon
    }
}

/// At the top of the panel, only while the Mac is hot. Nothing is done without a click.
struct HeatNotice: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let top = model.load.board?.heaviest
        HStack(spacing: 9) {
            Image(systemName: "thermometer.high").foregroundStyle(Tone.bad).frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.load.heat == .veryHot ? "O Mac está muito quente" : "O Mac está quente").fontWeight(.medium)
                if let top {
                    Text("\(top.name): \(Words.load(top.load))").font(.caption).foregroundStyle(
                        .secondary
                    )
                    .lineLimit(1).truncationMode(.middle)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if let top, top.kept == nil, model.slowsTasks {
                Button("Desacelerar") { model.load.slow(top) }.buttonStyle(PillButton()).fixedSize()
                    .accessibilityLabel("Desacelerar \(top.name)")
            }
        }
        .monospacedDigit()
        .padding(10)
        .background(Tone.bad.opacity(0.14), in: .rect(cornerRadius: 8))
        .padding(.horizontal, 10).padding(.top, 6)
    }
}

/// At the top of the panel while something is paused, so nobody forgets it.
struct PausedNotice: View {
    @Environment(AppModel.self) private var model
    let task: MacTask
    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "pause.fill").foregroundStyle(.secondary).frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(task.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                Text("Pausado").font(.caption).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Button("Continuar") { model.load.restore(task) }.buttonStyle(PillButton()).fixedSize()
                .accessibilityLabel("Continuar \(task.name)")
        }
        .padding(10)
        .background(Theme.surface, in: .rect(cornerRadius: 8))
        .padding(.horizontal, 10).padding(.top, 6)
    }
}

struct LoadSettings: View {
    @Environment(AppModel.self) private var model
    private static let kept = [
        "macOS", "O app em uso", "Quem usa o microfone", "Terminais", "Editores", "Claude e Codex", "Bancos de dados",
        "Cópias de arquivos",
    ]

    var body: some View {
        @Bindable var model = model
        SettingsGroup(
            "Carga",
            note:
                "O app pergunta ao macOS quanto cada programa usa. Para dizer “Testes do meu-projeto”, olha a pasta e procura nomes de ferramentas conhecidas no começo do comando. Nada disso é guardado nem sai deste Mac."
        ) {
            SettingsSwitch(
                "Mostrar quem pesa", detail: "Processador, memória e calor no painel.", isOn: $model.readsLoad)
            SettingsSwitch(
                "Avisar quando o Mac esquentar", detail: "Um termômetro na barra de menus e um aviso no painel.",
                isOn: $model.warnsHeat
            )
            .disabled(!model.readsLoad)
        }
        SettingsGroup(
            "Tarefas",
            note:
                "Desacelerar deixa a tarefa só com o que os outros não usam. Pausar interrompe testes, servidores, compilações e o que você abriu no terminal, até você continuar. Tudo volta com um clique ou ao fechar o app, e nada acontece sozinho."
        ) {
            SettingsRow("O app pode") {
                CapsuleChoice(
                    title: "O que o app pode fazer", choices: AppModel.TaskPower.allCases, selection: $model.taskPower
                ) {
                    switch $0 {
                    case .show: "Só mostrar"
                    case .slow: "Desacelerar"
                    case .pause: "Também pausar"
                    }
                }
            }
            .disabled(!model.readsLoad)
        }
        SettingsGroup("Nunca tocar") {
            Flow(spacing: 6) {
                ForEach(Self.kept, id: \.self) { name in
                    Text(name).font(.system(size: 12)).padding(.horizontal, 10).frame(height: 24)
                        .background(Theme.paper.opacity(0.07), in: .capsule)
                }
            }
            .padding(.vertical, 10)
        }
    }
}

extension Heat {
    fileprivate var words: String {
        switch self {
        case .normal: "Normal"
        case .warm: "Morno"
        case .hot: "Quente"
        case .veryHot: "Muito quente"
        }
    }
    fileprivate var tone: Color? { matters ? Tone.bad : nil }
}

extension MemoryRoom {
    fileprivate var words: String {
        switch self {
        case .plenty: "Folgada"
        case .tight: "Apertada"
        case .over: "No fim"
        }
    }
    fileprivate var tone: Color? { self == .plenty ? nil : self == .tight ? Tone.warm : Tone.bad }
}

/// Tells when the window a view is in can be seen, and when it is closed, minimized or covered.
struct Sight: NSViewRepresentable {
    let change: (Bool) -> Void
    func makeNSView(context: Context) -> Eye { Eye(change) }
    func updateNSView(_ eye: Eye, context: Context) {}
    static func dismantleNSView(_ eye: Eye, coordinator: ()) { eye.tell(false) }

    final class Eye: NSView {
        private let change: (Bool) -> Void
        private var sees = false
        init(_ change: @escaping (Bool) -> Void) {
            self.change = change
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            NotificationCenter.default.removeObserver(self)
            if let window {
                NotificationCenter.default.addObserver(
                    self, selector: #selector(look), name: NSWindow.didChangeOcclusionStateNotification, object: window)
            }
            look()
        }
        @objc private func look() { tell(window?.occlusionState.contains(.visible) == true) }
        func tell(_ sees: Bool) {
            guard sees != self.sees else { return }
            self.sees = sees
            // Not in the middle of drawing the view it changes.
            Task { [change] in change(sees) }
        }
    }
}
