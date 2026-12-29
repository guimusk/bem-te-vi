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

    /// What is wrong with the reads, if anything: the worst first. `broken` are the ones that fail among `total`.
    static func reading(
        _ broken: [(repo: String, error: FetchError)], of total: Int, online: Bool, pausedUntil: Date?,
        rate: RateInfo?, now: Date = .now
    ) -> Notice? {
        let unknown = "Não dá para saber o que está acontecendo agora."
        if !online { return Notice(symbol: "wifi.slash", title: "Sem internet", detail: unknown, blind: true) }
        if let pausedUntil {
            return Notice(
                symbol: "hourglass", title: "Limite de consultas do GitHub no fim",
                detail: "Volto a consultar às \(Words.clock(pausedUntil)).", blind: true)
        }
        let errors = broken.map(\.error)
        if let login = errors.lazy.compactMap(Notice.login).first { return login }
        if !errors.isEmpty, errors.count == total {
            let offline = errors.allSatisfy { $0 == .offline }
            return Notice(
                symbol: offline ? "wifi.slash" : "exclamationmark.icloud",
                title: offline ? "Sem internet" : "O GitHub não respondeu", detail: unknown, blind: true)
        }
        if !broken.isEmpty {
            let names = broken.map { $0.repo.split(separator: "/").last.map(String.init) ?? $0.repo }
            let access = errors.allSatisfy { $0 == .notFound || $0 == .forbidden }
            return Notice(
                symbol: "exclamationmark.triangle", title: "Não consegui ler: \(names.joined(separator: ", "))",
                detail: access ? "Confira o nome e se a sua conta tem acesso." : "Tento de novo sozinho.", blind: false)
        }
        if let rate, Rules.isLow(rate, now: now) {
            return Notice(
                symbol: "gauge.with.dots.needle.0percent", title: "Limite do GitHub quase no fim",
                detail: "Restam \(rate.remaining) consultas até \(Words.clock(rate.reset)). Vou consultar menos vezes.",
                blind: false)
        }
        return nil
    }

    /// The person has to fix their login before anything can be read.
    private static func login(_ error: FetchError) -> Notice? {
        switch error {
        case .ghMissing:
            Notice(
                symbol: "terminal", title: "Não achei o gh neste Mac",
                detail: "Instale o gh e entre na sua conta do GitHub.", blind: true)
        case .ghLoggedOut, .unauthorized:
            Notice(
                symbol: "person.crop.circle.badge.exclamationmark", title: "O gh está sem login",
                detail: "No Terminal, rode: gh auth login", blind: true)
        default: nil
        }
    }

    /// Why the list of projects to pick from couldn't be read.
    public static func catalog(_ error: FetchError) -> Notice {
        if case .rateLimited(let until) = error {
            return Notice(
                symbol: "hourglass", title: "Limite de consultas do GitHub no fim",
                detail: "Tente de novo às \(Words.clock(until)).", blind: true)
        }
        if let login = login(error) { return login }
        let offline = error == .offline
        return Notice(
            symbol: offline ? "wifi.slash" : "exclamationmark.icloud",
            title: offline ? "Sem internet" : "O GitHub não respondeu",
            detail: "Não consegui buscar os seus projetos.", blind: true)
    }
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

    /// Takes "owner/name" or a GitHub link, of the repository itself or of any page in it. Nil if it isn't one.
    public static func repoName(_ text: String) -> String? {
        var name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var isLink = false
        for prefix in ["https://", "http://", "ssh://", "git@", "www.", "github.com/", "github.com:"]
        where name.lowercased().hasPrefix(prefix) {
            name.removeFirst(prefix.count)
            isLink = prefix.hasPrefix("github.com")
        }
        if isLink {
            name = name.prefix { $0 != "?" && $0 != "#" }.split(separator: "/").prefix(2).joined(separator: "/")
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
        let days = s / 86400
        if days < 60 { return days == 1 ? "há 1 dia" : "há \(days) dias" }
        if days < 365 { return "há \(days / 30) meses" }
        return days < 730 ? "há 1 ano" : "há \(days / 365) anos"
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

    public static func count(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }

    /// "hoje às 10:55" or "29/12 às 10:55".
    public static func moment(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.day, .month], from: date)
        let day =
            calendar.isDate(date, inSameDayAs: now)
            ? "hoje" : String(format: "%02d/%02d", parts.day ?? 0, parts.month ?? 0)
        return "\(day) às \(clock(date))"
    }

    public static func clock(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Locale(identifier: "pt_BR")))
    }
}
