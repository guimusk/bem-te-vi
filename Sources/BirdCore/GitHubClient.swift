import Foundation

public final class GitHubClient: NSObject, RunsSource, TeamSource, CatalogSource, DetailsSource, URLSessionTaskDelegate
{
    private let login: GHToken
    private let session: URLSession

    public init(login: GHToken = GHToken()) {
        self.login = login
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.timeoutIntervalForRequest = 15
        config.waitsForConnectivity = false
        session = URLSession(configuration: config)
        super.init()
    }

    public func runs(repo: String, etag: String?) async throws -> Reply<[Run]> {
        let reply: Reply<RunsPage> = try await get("/repos/\(repo)/actions/runs?per_page=20", etag: etag)
        let runs = reply.value?.runs.map { run in
            var run = run
            run.repo = repo
            return run
        }
        return Reply(value: runs, etag: reply.etag, rate: reply.rate)
    }

    public func run(repo: String, id: Int64) async throws -> Reply<Run> {
        let reply: Reply<Run> = try await get("/repos/\(repo)/actions/runs/\(id)")
        var run = reply.value
        run?.repo = repo
        return Reply(value: run, rate: reply.rate)
    }

    public func progress(repo: String, id: Int64) async throws -> Reply<RunProgress> {
        let reply: Reply<JobsPage> = try await get("/repos/\(repo)/actions/runs/\(id)/jobs?per_page=50")
        return Reply(value: reply.value.map(RunProgress.init), rate: reply.rate)
    }

    public func heads(repo: String, etag: String?) async throws -> Reply<[Head]> {
        let reply: Reply<[ActivityRow]> = try await get("/repos/\(repo)/activity?per_page=30", etag: etag)
        return Reply(value: reply.value.map(Head.list), etag: reply.etag, rate: reply.rate)
    }

    public func statuses(repo: String, commit: String, etag: String?) async throws -> Reply<[CommitStatus]> {
        try await get("/repos/\(repo)/commits/\(commit)/statuses?per_page=100", etag: etag)
    }

    // MARK: - Team

    public func me() async throws -> String {
        let reply: Reply<UserRow> = try await get("/user")
        guard let login = reply.value?.login else { throw FetchError.badResponse }
        return login
    }

    public func activity(repo: String, etag: String?) async throws -> Reply<[TeamEvent]> {
        let reply: Reply<[ActivityRow]> = try await get("/repos/\(repo)/activity?per_page=100", etag: etag)
        return Reply(value: reply.value?.compactMap { $0.event(repo: repo) }, etag: reply.etag, rate: reply.rate)
    }

    public func pulls(repo: String, etag: String?) async throws -> Reply<[TeamEvent]> {
        let reply: Reply<[PullRow]> = try await get(
            "/repos/\(repo)/pulls?state=all&sort=created&direction=desc&per_page=30", etag: etag)
        return Reply(value: reply.value?.compactMap { $0.event(repo: repo) }, etag: reply.etag, rate: reply.rate)
    }

    public func title(repo: String, commit: String, by who: String?) async throws -> String? {
        let reply: Reply<CommitRow> = try await get("/repos/\(repo)/commits/\(commit)")
        if let who, reply.value?.author?.login?.lowercased() != who.lowercased() { return nil }
        let title = reply.value.map { Prose.title(ofCommit: $0.commit.message) }
        return title?.isEmpty == false ? title : nil
    }

    // MARK: - Details

    public func details(of event: TeamEvent) async throws -> EventDetails {
        if event.kind == .pullRequest {
            guard let number = Int(event.url.lastPathComponent) else { throw FetchError.notFound }
            let reply: Reply<PullDetailsRow> = try await get("/repos/\(event.repo)/pulls/\(number)")
            guard let row = reply.value else { throw FetchError.badResponse }
            return row.details
        }
        guard let commit = event.commit else { throw FetchError.notFound }
        if let before = event.before {
            do {
                let reply: Reply<CompareRow> = try await get("/repos/\(event.repo)/compare/\(before)...\(commit)")
                if let row = reply.value, !row.commits.isEmpty { return row.details }
            } catch FetchError.notFound {
                // The older commit may be gone. The new one still tells its part.
            }
        }
        let reply: Reply<CommitDetailsRow> = try await get("/repos/\(event.repo)/commits/\(commit)")
        guard let row = reply.value else { throw FetchError.badResponse }
        return row.details
    }

    // MARK: - Projects to pick from

    public func projects(page: Int) async throws -> Reply<[Project]> {
        try await get("/user/repos?sort=pushed&per_page=\(Catalog.pageSize)&page=\(page)")
    }

    public func project(_ name: String) async throws -> Project {
        let reply: Reply<Project> = try await get("/repos/\(name)")
        guard let project = reply.value else { throw FetchError.badResponse }
        return project
    }

    // MARK: -

    func ask<T: Decodable & Sendable>(_ query: CommitsQuery) async throws -> Reply<T> {
        try await get("/graphql", body: JSONEncoder().encode(query))
    }

    private func get<T: Decodable & Sendable>(
        _ path: String, etag: String? = nil, body: Data? = nil
    ) async throws -> Reply<T> {
        let token = try await login.token()
        do {
            return try await send(path, etag: etag, body: body, token: token)
        } catch FetchError.unauthorized {
            // The login may have been renewed in the terminal: ask once more.
            await login.discard(token)
            return try await send(path, etag: etag, body: body, token: login.token())
        }
    }

    private func send<T: Decodable & Sendable>(
        _ path: String, etag: String?, body: Data?, token: String
    ) async throws -> Reply<T> {
        guard let url = URL(string: "https://api.github.com" + path) else { throw FetchError.notFound }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("bem-te-vi", forHTTPHeaderField: "User-Agent")
        if let etag { request.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        if let body {
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request, delegate: self)
        } catch let error as URLError {
            switch error.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed: throw FetchError.offline
            default: throw FetchError.unreachable
            }
        }
        guard let http = response as? HTTPURLResponse else { throw FetchError.badResponse }
        return try Self.read(http, data)
    }

    /// Translates GitHub's answer. Kept apart from the network so it can be tested.
    static func read<T: Decodable & Sendable>(_ http: HTTPURLResponse, _ data: Data, now: Date = .now) throws -> Reply<
        T
    > {
        func number(_ header: String) -> Int? { http.value(forHTTPHeaderField: header).flatMap { Int($0) } }
        var rate: RateInfo?
        if let limit = number("X-RateLimit-Limit"), let remaining = number("X-RateLimit-Remaining"),
            let reset = number("X-RateLimit-Reset")
        {
            rate = RateInfo(limit: limit, remaining: remaining, reset: Date(timeIntervalSince1970: Double(reset)))
        }
        let etag = http.value(forHTTPHeaderField: "ETag")

        switch http.statusCode {
        case 200:
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            guard let value = try? decoder.decode(T.self, from: data) else { throw FetchError.badResponse }
            return Reply(value: value, etag: etag, rate: rate)
        case 304:
            return Reply(value: nil, etag: etag, rate: rate)
        case 401:
            throw FetchError.unauthorized
        case 403, 429:
            if let wait = number("Retry-After") {
                throw FetchError.rateLimited(until: now.addingTimeInterval(Double(wait)))
            }
            if let rate, rate.remaining == 0 { throw FetchError.rateLimited(until: rate.reset) }
            // GitHub's secondary limit: it comes without a deadline and asks for a wait of at least a minute.
            if http.statusCode == 429 || String(decoding: data, as: UTF8.self).contains("rate limit") {
                throw FetchError.rateLimited(until: now.addingTimeInterval(60))
            }
            throw FetchError.forbidden
        case 404:
            throw FetchError.notFound
        default:
            throw FetchError.server(http.statusCode)
        }
    }

    /// A renamed repository answers with a redirect. The login only ever follows to GitHub itself.
    public func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        guard request.url?.scheme == "https", request.url?.host() == "api.github.com" else { return nil }
        var next = request
        next.setValue(
            task.originalRequest?.value(forHTTPHeaderField: "Authorization"), forHTTPHeaderField: "Authorization")
        return next
    }
}
