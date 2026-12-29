import BirdCore
import SwiftUI

/// What is behind a news item: the message, the commits and the files.
struct EventDetailsView: View {
    @Environment(AppModel.self) private var model
    let event: TeamEvent

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch model.details.state(of: event) {
            case .reading:
                HStack(spacing: 8) {
                    ProgressView().controlSize(.mini)
                    Text("Buscando os detalhes…").foregroundStyle(.secondary)
                }
            case .failed(let error):
                Text(error.detailsText).foregroundStyle(.secondary)
                Button("Tentar de novo") { Task { await model.details.read(event) } }.buttonStyle(PillButton())
            case .ready(let details):
                ready(details)
            }
        }
        .font(.caption)
        .task(id: event.id) { await model.details.read(event) }
    }

    @ViewBuilder private func ready(_ details: EventDetails) -> some View {
        FactLine(facts(details))
        if let text = details.text {
            Text(verbatim: text).lineLimit(8).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
        let commits = details.commits.filter { $0.title != event.title }
        // A single commit is already named by the row, unless its title couldn't be read.
        if details.commitCount > 1 || event.title == nil, !commits.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(commits.prefix(4).enumerated()), id: \.offset) { _, commit in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "smallcircle.filled.circle").foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                        Text(verbatim: commit.title).lineLimit(1)
                        Spacer(minLength: 4)
                        if let who = commit.who, who != event.who {
                            Text(verbatim: who).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
                // GitHub may list fewer commits than there are.
                let named = details.commits.count - commits.count
                more(details.commitCount - named - 4, "commit", "commits")
            }
        }
        if !details.files.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(details.files.prefix(5), id: \.name) { file in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(verbatim: file.name).lineLimit(1).truncationMode(.head).help(file.name)
                        Spacer(minLength: 4)
                        ChangeCount(added: file.added, removed: file.removed)
                    }
                }
                more(details.fileCount - 5, "arquivo", "arquivos")
            }
        }
        if details.fileCount > 0 {
            HStack(spacing: 6) {
                Text(verbatim: summary(details)).foregroundStyle(.secondary)
                ChangeCount(added: details.added, removed: details.removed)
            }
        }
    }

    private func facts(_ details: EventDetails) -> [String] {
        let branch = details.into.map { "\(event.branch) → \($0)" } ?? event.branch
        return [details.pull?.words, branch, Words.moment(event.date, now: .now)].compactMap { $0 }
    }

    private func summary(_ details: EventDetails) -> String {
        let files =
            details.partial
            ? "Mais de \(details.fileCount) arquivos" : Words.count(details.fileCount, "arquivo", "arquivos")
        // There is no older commit to compare with, so the numbers are only the last one's.
        if event.kind == .branch || event.kind == .forcePush { return "Último commit: \(files)" }
        return details.commitCount > 1 ? "\(details.commitCount) commits, \(files)" : files
    }

    @ViewBuilder private func more(_ count: Int, _ one: String, _ many: String) -> some View {
        if count > 0 { Text("e mais \(Words.count(count, one, many))").foregroundStyle(.secondary) }
    }
}

/// What is behind a run: what it runs for and each of its jobs.
struct RunDetailsView: View {
    let run: Run, progress: RunProgress?
    private static let limit = 10

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title = run.title, title != run.branch {
                Text(verbatim: title).lineLimit(3).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            FactLine([run.who, run.cause, Words.moment(run.startedAt, now: .now)].compactMap { $0 })
            let jobs = progress?.jobs ?? []
            if jobs.isEmpty {
                Text(nothing).foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    // The ones that need attention come first, so the limit never hides them.
                    ForEach(Array(Job.ordered(jobs).prefix(Self.limit).enumerated()), id: \.offset) { _, job in
                        JobRow(job: job, live: !run.isFinished)
                    }
                    if jobs.count > Self.limit {
                        Text("e mais \(Words.count(jobs.count - Self.limit, "tarefa", "tarefas"))")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .font(.caption)
    }

    private var nothing: String {
        if run.host == .woodpecker { return "O passo a passo fica no Woodpecker." }
        return run.isFinished ? "O GitHub não informou as tarefas." : "As tarefas ainda não começaram."
    }
}

private struct JobRow: View {
    let job: Job
    let live: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: symbol).foregroundStyle(color).frame(width: 12).accessibilityLabel(words)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: job.name).lineLimit(1).truncationMode(.middle).help(job.name)
                if let step = job.step {
                    Text(verbatim: job.isFinished ? "Parou em: \(step)" : step).lineLimit(2)
                        .foregroundStyle(job.isFinished ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                }
            }
            Spacer(minLength: 4)
            if job.isRunning, live {
                TimelineView(.periodic(from: .now, by: 1)) { time($0.date) }
            } else {
                time(.now)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func time(_ now: Date) -> some View {
        if let duration = job.duration(now: now) {
            Text(Words.duration(duration)).monospacedDigit().foregroundStyle(.secondary).fixedSize()
        }
    }

    private var symbol: String {
        if !job.isFinished { return job.isRunning ? "circle.dotted.circle" : "clock" }
        if job.isSkipped { return "arrow.turn.up.right" }
        return switch job.outcome {
        case .success: "checkmark.circle.fill"
        case .failure: "xmark.octagon.fill"
        case .cancelled: "slash.circle"
        case .other: "minus.circle"
        }
    }

    private var color: Color {
        if !job.isFinished { return job.isRunning ? .blue : .orange }
        return switch job.outcome {
        case .success: .green
        case .failure: .red
        case .cancelled, .other: .secondary
        }
    }

    private var words: String {
        if !job.isFinished { return job.isRunning ? "Rodando" : "Na fila" }
        if job.isSkipped { return "Pulada" }
        return switch job.outcome {
        case .success: "Passou"
        case .failure: "Falhou"
        case .cancelled: "Cancelada"
        case .other: "Terminou"
        }
    }
}

/// Short facts in one line, or more if they don't fit.
private struct FactLine: View {
    let facts: [String]
    init(_ facts: [String]) { self.facts = facts }
    var body: some View {
        Text(verbatim: facts.joined(separator: " · ")).foregroundStyle(.secondary).textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Lines added and removed. The signs tell them apart without the colors.
private struct ChangeCount: View {
    let added: Int, removed: Int
    var body: some View {
        HStack(spacing: 5) {
            Text(verbatim: "+\(added)").foregroundStyle(.green)
            Text(verbatim: "−\(removed)").foregroundStyle(.red)
        }
        .monospacedDigit().fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(added) linhas a mais, \(removed) a menos")
    }
}

extension EventDetails.PullState {
    fileprivate var words: String {
        switch self {
        case .draft: "Rascunho"
        case .open: "Aberto"
        case .merged: "Com merge"
        case .closed: "Fechado sem merge"
        }
    }
}
