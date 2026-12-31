import BirdCore
import SwiftUI

/// Today's tokens of each coding agent, in the panel.
struct UsageSection: View {
    @Environment(AppModel.self) private var model
    let openDetails: () -> Void

    var body: some View {
        TimelineView(.everyMinute) { time in
            let board = model.usage.today(at: time.date)
            VStack(alignment: .leading, spacing: 0) {
                SectionTitle("Uso de IA hoje")
                UsageTools(board: board, now: time.date).padding(.horizontal, 14).padding(.vertical, 5)
                if board?.total.new ?? 0 > 0 || !model.usage.limits.isEmpty {
                    Button(action: openDetails) {
                        HStack {
                            Text(board?.total.new ?? 0 > 0 ? "Por hora e por projeto" : "Ver mais")
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                        }
                    }
                    .buttonStyle(RowLink())
                }
            }
        }
    }
}

/// One line for each agent, with what it used.
private struct UsageTools: View {
    @Environment(AppModel.self) private var model
    let board: UsageBoard?, now: Date
    /// With the color of each one in the chart, the lines are its legend too.
    var asLegend = false

    var body: some View {
        VStack(spacing: 7) {
            ForEach(asLegend ? board?.tools ?? [] : model.usage.shown) { tool in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        ToolMark(tool: tool).frame(width: 18)
                        Text(tool.name)
                        if asLegend { RoundedRectangle(cornerRadius: 3).fill(tool.color).frame(width: 10, height: 10) }
                        Spacer(minLength: 8)
                        if model.aiTools.contains(tool) {
                            Text(words(tool)).foregroundStyle(.secondary).monospacedDigit()
                                .contentTransition(.numericText())
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(tool.name)
                    .accessibilityValue(model.aiTools.contains(tool) ? words(tool) : "")
                    if !asLegend { LimitLine(tool: tool, now: now).padding(.leading, 26) }
                }
            }
        }
    }

    private func words(_ tool: AITool) -> String {
        if model.usage.absent.contains(tool) { return "Não encontrei neste Mac" }
        guard let tokens = board?.byTool[tool] else { return "Contando…" }
        return tokens.new == 0 ? "Nada ainda" : "\(Words.tokens(tokens.new)) tokens"
    }
}

/// The page behind it: the day hour by hour, and in which projects.
struct UsagePage: View {
    @Environment(AppModel.self) private var model
    let close: () -> Void
    @State private var tall = false

    var body: some View {
        TimelineView(.everyMinute) { time in
            VStack(alignment: .leading, spacing: 0) {
                PageTitle("Uso de IA", close: close).padding(14)
                FitHeight(limit: FitHeight.panel) {
                    ScrollView {
                        content(model.usage.today(at: time.date), time.date)
                            .padding(.bottom, 14)
                            .measured { tall = $0 > FitHeight.panel }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .slimScrollBar(shown: tall)
                }
            }
        }
    }

    @ViewBuilder private func content(_ board: UsageBoard?, _ now: Date) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            LimitGroups(now: now)
            if let board, board.total.new > 0 {
                UsageChart(board: board, hour: Calendar.current.component(.hour, from: now)).padding(.horizontal, 14)
                if board.tools.count > 1 {
                    UsageTools(board: board, now: now, asLegend: true).padding(.horizontal, 14).padding(.vertical, 12)
                }
                SectionTitle("Por projeto")
                Bars(
                    rows: board.places.map { .init(name: $0.name, count: $0.new, short: Words.tokens($0.new)) },
                    nameWidth: 112
                )
                .padding(.horizontal, 14).padding(.vertical, 6)
                Text(
                    "Conta o que foi enviado pela primeira vez e o que foi escrito. À parte, \(Words.tokens(board.total.reread)) relidos do cache."
                )
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14).padding(.top, 8)
            } else if model.usage.limits.isEmpty {
                UsageTools(board: board, now: now).padding(.horizontal, 14).padding(.vertical, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - What is left

/// A bar that empties, like a tank.
private struct LimitBar: View {
    /// Nil when nobody knows.
    let left: Int?
    var body: some View {
        GeometryReader { room in
            ZStack(alignment: .leading) {
                Capsule().fill(Tone.steps[0])
                if let left, left > 0 {
                    Capsule().fill(Tone.left(left)).frame(width: max(5, room.size.width * Double(left) / 100))
                }
            }
        }
        .frame(height: 5)
        .accessibilityHidden(true)
    }
}

/// In the panel, under the agent's name: only the window nearest to its end.
private struct LimitLine: View {
    @Environment(AppModel.self) private var model
    let tool: AITool, now: Date

    var body: some View {
        if let limit = model.usage.limits[tool], let window = limit.tightest(at: now) {
            let left = window.left(at: now)
            VStack(spacing: 4) {
                LimitBar(left: left)
                HStack(spacing: 8) {
                    if let left {
                        Text("Resta \(left)% \(Words.ofWindow(window.minutes))").foregroundStyle(Tone.leftWords(left))
                        Spacer(minLength: 0)
                        Text("renova \(Words.moment(window.renews, from: now))").foregroundStyle(.secondary)
                    } else {
                        Text("Renovou. Falta uma leitura nova.").foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                    }
                }
                .font(.caption).monospacedDigit().lineLimit(1)
            }
            .accessibilityElement(children: .combine)
        } else if tool == .claude, model.usage.isLinked {
            Text("O limite chega com a próxima resposta de uma sessão nova.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// In the page: every window of each agent, when it renews and, if it won't last, when it ends.
private struct LimitGroups: View {
    @Environment(AppModel.self) private var model
    let now: Date

    var body: some View {
        let tools = model.usage.shown.filter { model.usage.limits[$0] != nil }
        VStack(alignment: .leading, spacing: 20) {
            ForEach(tools) { tool in
                if let limit = model.usage.limits[tool] { group(tool, limit) }
            }
            if model.usage.shown.contains(.claude), !model.usage.isLinked {
                Button {
                    model.settingsTab = .usage
                    model.openSettings()
                } label: {
                    HStack {
                        Text("Ver quanto resta do limite do Claude Code")
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                    }
                }
                .buttonStyle(RowLink()).padding(.horizontal, -14)
            }
        }
        .padding(.horizontal, 14).padding(.bottom, 16)
    }

    private func group(_ tool: AITool, _ limit: PlanLimit) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                ToolMark(tool: tool).frame(width: 18)
                Text(tool.name)
                Spacer(minLength: 8)
                Text("lido \(Words.moment(limit.readAt, from: now))").font(.caption).foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .accessibilityElement(children: .combine)
            ForEach(limit.windows) { window in
                let left = window.left(at: now)
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(Words.window(window.minutes))
                        Spacer(minLength: 8)
                        Text(left.map { "resta \($0)%" } ?? "sem leitura").fontWeight(.semibold)
                            .foregroundStyle(left.map(Tone.leftWords) ?? Theme.paper.opacity(0.6))
                            .contentTransition(.numericText())
                    }
                    LimitBar(left: left)
                    Text(small(limit, window)).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .monospacedDigit()
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func small(_ limit: PlanLimit, _ window: PlanLimit.Window) -> String {
        let renews = Words.moment(window.renews, from: now)
        guard window.left(at: now) != nil else { return "Renovou \(renews). O número volta com a próxima resposta." }
        guard let end = limit.ends(window, at: now) else { return "Renova \(renews)" }
        return "Renova \(renews). Nesse ritmo, acaba \(Words.moment(end, from: now))"
    }
}

/// At the top of the panel, only while a limit is near its end.
struct LowLimitNotice: View {
    let low: LowLimit
    var body: some View {
        HStack(spacing: 9) {
            ToolMark(tool: low.tool).frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(low.left == 0 ? "\(low.tool.name): o limite acabou" : "\(low.tool.name): resta \(low.left)%")
                    .fontWeight(.medium)
                TimelineView(.everyMinute) { time in
                    Text(
                        "O limite \(Words.ofWindow(low.window.minutes)) renova \(Words.moment(low.window.renews, from: time.date))"
                    )
                    .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .monospacedDigit()
        .padding(10)
        .background(Tone.left(low.left).opacity(0.14), in: .rect(cornerRadius: 8))
        .padding(.horizontal, 10).padding(.top, 6)
        .accessibilityElement(children: .combine)
    }
}

extension Tone {
    static let warm = Theme.adaptive(dark: 0xFFB04A, light: 0xA86200)
    /// Gold while there is plenty. The number is always beside it: the color doesn't speak alone.
    static func left(_ left: Int) -> Color {
        left <= PlanLimit.spent ? bad : left <= PlanLimit.low ? warm : gold
    }
    static func leftWords(_ left: Int) -> Color { left <= PlanLimit.low ? Tone.left(left) : Theme.paper }
}

// MARK: - The day

/// The total and a column for each hour. Under the pointer, the words below the number tell that hour.
private struct UsageChart: View {
    let board: UsageBoard, hour: Int
    @State private var whisper = Whisper()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(Words.tokens(board.total.new)).font(.system(size: 38, weight: .semibold)).monospacedDigit()
                Text("tokens novos hoje")
            }
            .accessibilityElement(children: .combine)
            UsageWords(quiet: busiest).padding(.bottom, 8)
            Columns("Tokens novos por hora", columns, height: 96)
        }
        .coordinateSpace(.named(Whisper.space))
        .environment(whisper)
    }

    private var busiest: String {
        let top = (0..<24).max { board.count(at: $0) < board.count(at: $1) } ?? hour
        return "A hora mais cheia foi às \(top)h, com \(Words.tokens(board.count(at: top)))"
    }

    private var columns: [Columns.Column] {
        board.span(now: hour).map { hour in
            let parts = board.tools.map { (tool: $0, count: board.hours[$0]?[hour] ?? 0) }
            var tell = "Às \(hour)h: \(Words.tokens(board.count(at: hour)))"
            if parts.count > 1 {
                tell += " (" + parts.map { "\($0.tool.name) \(Words.tokens($0.count))" }.joined(separator: ", ") + ")"
            }
            return .init(label: "\(hour)h", tell: tell, parts: parts.map { ($0.tool.color, Double($0.count)) })
        }
    }
}

/// Apart from the chart, so that moving the pointer only redraws the words.
private struct UsageWords: View {
    @Environment(Whisper.self) private var whisper
    let quiet: String
    var body: some View {
        Text(whisper.text ?? quiet).font(.caption).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
            .accessibilityHidden(whisper.text != nil)
    }
}

/// Which agents are counted, and what that means.
struct UsageSettings: View {
    @Environment(AppModel.self) private var model

    private var linkDetail: String {
        switch model.usage.linkFailure {
        case .notFound: return "Não encontrei o Claude Code neste Mac."
        case .taken: return "Não consegui mexer em ~/.claude/skills/bem-te-vi. Veja se já existe outra coisa ali."
        case nil: break
        }
        guard model.usage.isLinked else { return "Para quem tem plano por assinatura." }
        guard let limit = model.usage.limits[.claude] else {
            return "Ligado. Abra uma sessão nova: o número chega com a primeira resposta."
        }
        return "Ligado. Lido \(Words.moment(limit.readAt, from: .now))."
    }

    var body: some View {
        SettingsGroup(
            "Contar os tokens de hoje",
            note:
                "O app lê os arquivos que cada um já grava neste Mac e fica só com a contagem, a hora e o nome do projeto. O texto das conversas é descartado na hora, e nada sai daqui."
        ) {
            ForEach(AITool.allCases) { tool in
                let isOn = Binding(
                    get: { model.aiTools.contains(tool) },
                    set: { if $0 { model.aiTools.insert(tool) } else { model.aiTools.remove(tool) } })
                HStack(spacing: 10) {
                    ToolMark(tool: tool)
                    SettingsSwitch(
                        tool.name,
                        detail: model.usage.absent.contains(tool)
                            ? "Não encontrei sessões dele neste Mac."
                            : tool == .codex
                                ? "Aparece no painel, com quanto resta do limite."
                                : "Aparece no painel, por hora e por projeto.",
                        isOn: isOn)
                }
            }
        }
        SettingsGroup(
            "Quanto resta do limite",
            note:
                "Ligar põe uma extensão pequena em ~/.claude/skills. É o próprio Claude Code que conta ao app a porcentagem usada e quando renova: sem login, sem rede e sem mexer nos seus ajustes. Desligar apaga a extensão."
        ) {
            HStack(spacing: 10) {
                ToolMark(tool: .claude)
                SettingsSwitch(
                    "Limite do Claude Code", detail: linkDetail,
                    isOn: Binding(get: { model.usage.isLinked }, set: { model.usage.link($0) }))
            }
        }
        SettingsGroup("O que entra na conta") {
            SettingsRow(
                "Tokens novos", detail: "O que foi enviado pela primeira vez e o que foi escrito na resposta.")
            SettingsRow(
                "Cache à parte",
                detail: "A cada resposta, a conversa inteira é relida do cache. Somar isso esconderia o resto.")
        }
    }
}

/// The agent's own mark. The trademarks belong to Anthropic and OpenAI.
struct ToolMark: View {
    let tool: AITool
    static let images = Dictionary(
        uniqueKeysWithValues: AITool.allCases.map { tool in
            (tool, Bundle.main.url(forResource: tool.rawValue, withExtension: "svg").flatMap(NSImage.init(contentsOf:)))
        })

    var body: some View {
        if let image = Self.images[tool] ?? nil {
            Image(nsImage: image).resizable().frame(width: 16, height: 16).accessibilityHidden(true)
        }
    }
}

extension AITool {
    fileprivate var color: Color { self == .claude ? Tone.gold : Tone.slate }
}
