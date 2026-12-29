import Foundation

public enum Change: Equatable, Sendable {
    case started(Run)
    case finished(Run)
}

public enum BarIcon: Equatable, Sendable {
    case loading, idle, failed, unknown
    case busy(Int)
}

public struct Notice: Equatable, Sendable {
    public let symbol: String, title: String, detail: String
    /// True when the app doesn't know the current situation, so it can't claim that nothing is running.
    public let blind: Bool
}

public enum Rules {
    public static let idleInterval: TimeInterval = 30
    public static let busyInterval: TimeInterval = 12
    public static let savingInterval: TimeInterval = 120
    /// Below this the app stops and leaves the rest of the limit to `gh`.
    public static let reserve = 100

    public static func isLow(_ rate: RateInfo?, now: Date) -> Bool {
        guard let rate, rate.reset > now else { return false }
        return rate.remaining < max(500, rate.limit / 10)
    }

    public static func interval(busy: Bool, rate: RateInfo?, now: Date) -> TimeInterval {
        isLow(rate, now: now) ? savingInterval : busy ? busyInterval : idleInterval
    }

    /// Compares two reads of the same repository. The first read announces nothing.
    public static func changes(from old: [Run]?, lastRead: Date?, to new: [Run], now: Date) -> [Change] {
        guard let old, let lastRead else { return [] }
        let before = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return new.reversed().compactMap { run in
            let known = before[run.id]
            if !run.isFinished { return known == nil ? .started(run) : nil }
            guard known?.isFinished != true, run.conclusion != "skipped" else { return nil }
            // A quick run, which started and finished between two reads.
            if known == nil, run.updatedAt < lastRead.addingTimeInterval(-60) { return nil }
            // The Mac was asleep or offline: don't pour out old notifications.
            if now.timeIntervalSince(run.updatedAt) > 600 { return nil }
            return .finished(run)
        }
    }

    /// The runs the menu bar draws: the ones running and the ones that have just ended, always in the same order.
    public static func lineup(active: [Run], ended: [Run]) -> [Run] {
        let finished = Set(ended.map(\.id))
        return (active.filter { $0.isBusy && !finished.contains($0.id) } + ended)
            .sorted { ($0.startedAt, $0.id) < ($1.startedAt, $1.id) }
    }

    public static func icon(loaded: Bool, busy: Int, lastFailed: Bool, notice: Notice?, partial: Bool) -> BarIcon {
        if notice?.blind == true { return .unknown }
        // A repository just added is still being read: what is known about the others stays.
        if busy > 0 { return .busy(busy) }
        if !loaded { return .loading }
        if partial { return .unknown }
        return lastFailed ? .failed : .idle
    }

    /// Takes "owner/name" or a GitHub link. Nil if it isn't a repository.
    public static func repoName(_ text: String) -> String? {
        var name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["https://", "http://", "github.com/"] where name.hasPrefix(prefix) {
            name.removeFirst(prefix.count)
        }
        if name.hasSuffix("/") { name.removeLast() }
        if name.hasSuffix(".git") { name.removeLast(4) }
        return name.wholeMatch(of: /[A-Za-z0-9-]+\/[A-Za-z0-9._-]+/) == nil ? nil : name
    }
}

public enum Words {
    public static func load(running: Int, queued: Int) -> String {
        if queued == 0 { return "\(running) rodando" }
        return running == 0 ? "\(queued) na fila" : "\(running) rodando, \(queued) na fila"
    }

    public static func duration(_ seconds: TimeInterval) -> String {
        let s = Int(max(0, seconds))
        if s < 60 { return "\(s) s" }
        if s < 3600 { return s % 60 == 0 ? "\(s / 60) min" : "\(s / 60) min \(s % 60) s" }
        return "\(s / 3600) h \(s % 3600 / 60) min"
    }

    public static func ago(_ date: Date, now: Date) -> String {
        let s = Int(max(0, now.timeIntervalSince(date)))
        if s < 60 { return "agora" }
        if s < 3600 { return "há \(s / 60) min" }
        if s < 86400 { return "há \(s / 3600) h" }
        return s < 172_800 ? "há 1 dia" : "há \(s / 86400) dias"
    }

    /// The step's name without the noise: "Run actions/checkout@11d59…" becomes "checkout".
    public static func step(_ name: String) -> String {
        switch name {
        case "Set up job", "Set up runner", "Initialize containers": return "Preparando a máquina"
        case "Complete job", "Complete runner", "Stop containers": return "Encerrando"
        default: break
        }
        if name.hasPrefix("Post ") { return "Encerrando" }
        guard name.hasPrefix("Run ") else { return name }
        let command = String(name.dropFirst(4))
        guard let action = command.split(separator: "@").first, action.contains("/"), !action.contains(" "),
            let last = action.split(separator: "/").last
        else { return command }
        return String(last)
    }

    public static func short(_ text: String, _ limit: Int) -> String {
        text.count <= limit ? text : text.prefix(limit - 1).trimmingCharacters(in: .whitespaces) + "…"
    }

    public static func clock(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Locale(identifier: "pt_BR")))
    }
}
