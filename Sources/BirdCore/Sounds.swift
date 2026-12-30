import Foundation

/// What the bird has a sound for, from the least to the most important.
public enum Cue: String, CaseIterable, Comparable, Sendable {
    case started, commit, pull, merge, passed, failed

    public static func < (a: Cue, b: Cue) -> Bool { a.rank < b.rank }
    private var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }
    static let team: Set<Cue> = [.commit, .pull, .merge]

    /// In the app's Resources. `tools/song.py` and `tools/sounds.py` make them.
    public var file: String { self == .commit ? "bem-te-vi.caf" : "\(rawValue).caf" }
}

extension TeamEvent {
    public var cue: Cue {
        switch topic {
        case .pulls: .pull
        case .merges: .merge
        case .commits, .runs: .commit
        }
    }
}

extension Run {
    /// Nil when it ended in some other way, such as cancelled: nothing passed and nothing broke. Also for what the
    /// clock starts, every hour perhaps: only its failure is worth a sound.
    public var cue: Cue? {
        if isScheduled, !isFinished || outcome != .failure { return nil }
        guard isFinished else { return .started }
        return switch outcome {
        case .success: .passed
        case .failure: .failed
        case .cancelled, .other: nil
        }
    }
}

/// The sounds the person turned off.
public enum MutedCues {
    /// Earlier versions had a single switch, for the team's news.
    public static func read(saved: [String]?, teamSound: Bool?) -> Set<Cue> {
        if let saved { return Set(saved.compactMap(Cue.init)) }
        return teamSound == false ? Cue.team : []
    }
    public static func names(_ muted: Set<Cue>) -> [String] { muted.map(\.rawValue).sorted() }
}

/// Decides when the bird is heard. Kept apart from the sound so it can be tested.
public struct SoundRules: Sendable {
    public enum Answer: Sendable, Equatable {
        /// With the sound, once the one before it is over.
        case sound(after: TimeInterval)
        /// Shows the movement, without sound.
        case quiet
    }
    /// Between one sound and the next, unless the next one matters more.
    public static let pause: TimeInterval = 20
    /// The longest a sound takes: two are never heard at once.
    public static let turn: TimeInterval = 3
    /// For the same person on the same branch: four fixes pushed in five minutes are heard once.
    public static let sameWork: TimeInterval = 300
    private var last: (cue: Cue, date: Date)?
    private var heard: [String: (cue: Cue, date: Date)] = [:]

    public init() {}

    /// `works` says whose work it is about. A run has none: it is news each time it starts or ends.
    public mutating func ask(_ cue: Cue, works: Set<String> = [], now: Date, soundOn: Bool, inCall: Bool) -> Answer {
        guard soundOn, !inCall else { return .quiet }
        var wait: TimeInterval = 0
        if let last {
            // Below zero, the last sound is still waiting for its turn. Much below, the clock was set back,
            // which can't silence the bird forever.
            let since = now.timeIntervalSince(last.date)
            if (-Self.turn..<Self.pause).contains(since) {
                guard cue > last.cue else { return .quiet }
                wait = max(0, Self.turn - since)
            }
        }
        heard = heard.filter { (0..<Self.sameWork).contains(now.timeIntervalSince($0.value.date)) }
        let isNew = works.isEmpty || works.contains { work in heard[work].map { $0.cue < cue } ?? true }
        guard isNew else { return .quiet }
        for work in works { heard[work] = (max(cue, heard[work]?.cue ?? cue), now) }
        last = (cue, now.addingTimeInterval(wait))
        return .sound(after: wait)
    }
}
