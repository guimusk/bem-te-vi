import Foundation

/// What can happen in a project.
public enum Topic: String, CaseIterable, Sendable {
    case commits, pulls, merges, runs
}

/// How much the person wants to know about a topic. Being notified includes seeing it.
public enum Level: String, CaseIterable, Comparable, Sendable {
    case hidden, shown, notified
    public static func < (a: Level, b: Level) -> Bool { a.rank < b.rank }
    private var rank: Int { self == .hidden ? 0 : self == .shown ? 1 : 2 }
}

/// A project the person follows, and what they want from it. Everything is on until they say otherwise.
public struct Follow: Sendable, Equatable, Identifiable {
    /// Beyond this, the requests add up to more than GitHub likes to see from a single app.
    public static let limit = 50

    public let repo: String
    /// Only what differs from the default.
    private var levels: [Topic: Level] = [:]

    public init(_ repo: String) { self.repo = repo }

    /// GitHub doesn't tell upper from lower case in names.
    public var id: String { repo.lowercased() }

    public subscript(topic: Topic) -> Level {
        get { levels[topic] ?? .notified }
        set { levels[topic] = newValue == .notified ? nil : newValue }
    }

    public func sees(_ topic: Topic) -> Bool { self[topic] >= .shown }
    public func notifies(_ topic: Topic) -> Bool { self[topic] == .notified }

    /// The same choices, for another project.
    public func copy(to repo: String) -> Follow {
        var copy = Follow(repo)
        copy.levels = levels
        return copy
    }
}

extension Follow: Codable {
    private enum CodingKeys: String, CodingKey { case repo, levels }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        repo = try c.decode(String.self, forKey: .repo)
        // A topic or level from a newer version is left at the default instead of losing the whole list.
        for (key, value) in try c.decodeIfPresent([String: String].self, forKey: .levels) ?? [:] {
            if let topic = Topic(rawValue: key), let level = Level(rawValue: value) { self[topic] = level }
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(repo, forKey: .repo)
        try c.encode(
            Dictionary(uniqueKeysWithValues: levels.map { ($0.key.rawValue, $0.value.rawValue) }), forKey: .levels)
    }
}

/// The saved list. Earlier versions kept only the names.
public enum FollowList {
    public static func read(saved: Data?, names: [String]?) -> [Follow] {
        if let saved, let follows = try? JSONDecoder().decode([Follow].self, from: saved) { return follows }
        return (names ?? []).map { Follow($0) }
    }
    public static func data(_ follows: [Follow]) -> Data? { try? JSONEncoder().encode(follows) }
}

extension TeamEvent {
    public var topic: Topic {
        switch kind {
        case .push, .forcePush, .branch: .commits
        case .pullRequest: .pulls
        case .merge: .merges
        }
    }
}
