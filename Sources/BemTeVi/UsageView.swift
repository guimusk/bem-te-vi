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
                UsageTools(board: board).padding(.horizontal, 14).padding(.vertical, 5)
                if let board, board.total.new > 0 {
                    Button(action: openDetails) {
                        HStack {
                            Text("Por hora e por projeto")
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
    let board: UsageBoard?
    /// With the color of each one in the chart, the lines are its legend too.
    var asLegend = false

    var body: some View {
        VStack(spacing: 7) {
            ForEach(AITool.allCases.filter(model.aiTools.contains)) { tool in
                HStack(spacing: 8) {
                    ToolMark(tool: tool).frame(width: 18)
                    Text(tool.name)
                    if asLegend { RoundedRectangle(cornerRadius: 3).fill(tool.color).frame(width: 10, height: 10) }
                    Spacer(minLength: 8)
                    Text(words(tool)).foregroundStyle(.secondary).monospacedDigit()
                        .contentTransition(.numericText())
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(tool.name)
                .accessibilityValue(words(tool))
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
            if let board, board.total.new > 0 {
                UsageChart(board: board, hour: Calendar.current.component(.hour, from: now)).padding(.horizontal, 14)
                if board.tools.count > 1 {
                    UsageTools(board: board, asLegend: true).padding(.horizontal, 14).padding(.vertical, 12)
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
            } else {
                UsageTools(board: board).padding(.horizontal, 14).padding(.vertical, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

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
                            ? "Não encontrei sessões dele neste Mac." : "Aparece no painel, por hora e por projeto.",
                        isOn: isOn)
                }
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
    private static let images = Dictionary(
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
