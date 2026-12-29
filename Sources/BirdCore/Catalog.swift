import Foundation
import Observation

/// A repository the person's account can read.
public struct Project: Decodable, Sendable, Equatable, Identifiable {
    public let name: String, isPrivate: Bool, isArchived: Bool
    /// The last push, by anyone. Nil for an empty repository.
    public let pushedAt: Date?

    public var id: String { name.lowercased() }
    public var owner: String { name.split(separator: "/").first.map(String.init) ?? "" }
    public var short: String { name.split(separator: "/").last.map(String.init) ?? name }

    enum CodingKeys: String, CodingKey {
        case name = "full_name"
        case isPrivate = "private"
        case isArchived = "archived"
        case pushedAt = "pushed_at"
    }

    public init(name: String, isPrivate: Bool = false, isArchived: Bool = false, pushedAt: Date? = nil) {
        self.name = name
        self.isPrivate = isPrivate
        self.isArchived = isArchived
        self.pushedAt = pushedAt
    }
}

public protocol CatalogSource: Sendable {
    /// One page of up to `Catalog.pageSize` repositories, the most recently pushed first.
    func projects(page: Int) async throws -> Reply<[Project]>
    func project(_ name: String) async throws -> Project
}

/// The projects within reach of the person's account, to pick from. Read only while they are choosing.
@MainActor @Observable
public final class Catalog {
    public nonisolated static let pageSize = 100
    nonisolated static let lastPage = 10
    static let fresh: TimeInterval = 300

    /// The most recently pushed first, without the archived ones.
    public private(set) var projects: [Project] = []
    public private(set) var loading = false
    public private(set) var error: FetchError?
    /// There are more than the app lists: the others can still be added by name.
    public private(set) var truncated = false
    @ObservationIgnored private var lastRead: Date?
    @ObservationIgnored private let source: CatalogSource

    public init(source: CatalogSource) { self.source = source }

    /// Reads the list again if it is old, or if the person asks.
    public func load(force: Bool = false, now: Date = .now) async {
        if loading { return }
        if !force, let lastRead, (0..<Self.fresh).contains(now.timeIntervalSince(lastRead)) { return }
        loading = true
        error = nil
        defer { loading = false }
        let first = projects.isEmpty
        var found: [Project] = []
        var seen: Set<String> = []
        var more = true
        var page = 1
        do {
            while more, page <= Self.lastPage {
                let rows = try await source.projects(page: page).value ?? []
                // A push between two pages moves a repository, which then comes twice.
                found += rows.filter { !$0.isArchived && seen.insert($0.id).inserted }
                // The first time, each page is shown as it arrives. Later, the list on screen stays until the end.
                if first { projects = found }
                more = rows.count == Self.pageSize
                page += 1
            }
            projects = found
            truncated = more
            lastRead = now
        } catch { self.error = error as? FetchError ?? .unreachable }
    }

    /// A repository by name, to add one that isn't on the list, such as someone else's open source project.
    public func find(_ name: String) async throws -> Project { try await source.project(name) }

    /// The projects that match every word typed, in any order. A pasted link finds its repository.
    public nonisolated static func search(_ projects: [Project], text: String, owner: String?) -> [Project] {
        func plain(_ text: String) -> String {
            text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        }
        let words = plain(Rules.repoName(text) ?? text).split(whereSeparator: \.isWhitespace)
        return projects.filter { project in
            guard owner == nil || project.owner == owner else { return false }
            let name = plain(project.name)
            return words.allSatisfy { name.contains($0) }
        }
    }

    /// Whoever owns the projects, the busiest lately first.
    public var owners: [String] {
        var seen = Set<String>()
        return projects.map(\.owner).filter { seen.insert($0).inserted }
    }
}

extension FetchError {
    /// Why the details of a news item couldn't be read.
    public var detailsText: String {
        switch self {
        case .notFound, .forbidden: "O GitHub não mostra mais os detalhes disto."
        default: addingText
        }
    }

    /// Why a repository typed by hand couldn't be added.
    public var addingText: String {
        switch self {
        case .notFound, .forbidden: "Não achei esse repositório. Confira o nome e se a sua conta tem acesso."
        case .offline: "Sem internet. Tente de novo quando a conexão voltar."
        case .rateLimited(let until): "Limite de consultas do GitHub no fim. Tente de novo às \(Words.clock(until))."
        case .ghMissing, .ghLoggedOut, .unauthorized: "O gh está sem login. No Terminal, rode: gh auth login"
        case .unreachable, .server, .badResponse: "O GitHub não respondeu. Tente de novo."
        }
    }
}
