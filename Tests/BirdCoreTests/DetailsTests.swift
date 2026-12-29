import Foundation
import Testing

@testable import BirdCore

private func read<T: Decodable & Sendable>(_ json: String) throws -> T {
    let answer = HTTPURLResponse(
        url: URL(string: "https://api.github.com")!, statusCode: 200, httpVersion: nil, headerFields: [:])!
    let reply: Reply<T> = try GitHubClient.read(answer, Data(json.utf8))
    return try #require(reply.value)
}

@Suite struct ProseTests {
    @Test func aMergeIsCalledByThePullRequestsTitle() {
        let merge = "Merge pull request #12 from dono/feat/x\n\nCarrinho lembra os itens"
        #expect(Prose.title(ofCommit: merge) == "Carrinho lembra os itens (#12)")
        #expect(Prose.body(ofCommit: merge) == nil)
        #expect(Prose.title(ofCommit: "Merge pull request #12 from dono/x") == "Merge pull request #12 from dono/x")
        #expect(Prose.title(ofCommit: "fix: um acerto\n\nPorque sim.") == "fix: um acerto")
        #expect(Prose.title(ofCommit: "") == "")
    }

    @Test func theBodyLosesTheMarksAndTheTrailers() {
        let message =
            "feat: tela nova\n\n## Por quê\n\n\n- **Um** motivo\n* `outro`\n\nCo-Authored-By: Lia <lia@exemplo>\n"
        #expect(Prose.body(ofCommit: message) == "Por quê\n• Um motivo\n• outro")
        #expect(Prose.body(ofCommit: "só o título") == nil)
    }

    @Test func theBodyDoesNotRepeatTheTitleNorBreakSentences() {
        let squash = """
            fix: um acerto (#7)

            fix: um acerto

            Uma frase que
            continua aqui.

            - Um item que
              também continua
            - Outro
            ## Título
            Texto

                let codigo = 1
                let outro = 2

            Co-authored-by: Lia <lia@exemplo>
            """
        #expect(
            Prose.body(ofCommit: squash)
                == "Uma frase que continua aqui.\n\n• Um item que também continua\n• Outro\nTítulo\nTexto\n\nlet codigo = 1\nlet outro = 2"
        )
    }

    @Test func codeKeepsItsLines() {
        #expect(
            Prose.body(ofCommit: "feat: x\n\nAssim:\n```swift\num()\ndois()\n```\nFim") == "Assim:\num()\ndois()\nFim")
    }

    @Test func aDescriptionThatIsOnlyTheTemplateIsEmpty() {
        #expect(Prose.plain("<!-- O que muda?\nE por quê? -->\r\n\r\n") == nil)
        #expect(Prose.plain("Antes\r\n<!-- nada -->\r\nDepois") == "Antes\n\nDepois")
    }
}

@Suite struct DetailsAnswerTests {
    @Test func severalCommitsNewestFirst() throws {
        let row: CompareRow = try read(
            """
            {"total_commits":2,"commits":[{"commit":{"message":"primeiro"},"author":{"login":"lia"}},
            {"commit":{"message":"segundo\\n\\nO motivo."},"author":null}],
            "files":[{"filename":"a.txt","additions":3,"deletions":1},{"filename":"b.png"}]}
            """)
        let all = row.details
        #expect(all.commits.map(\.title) == ["segundo", "primeiro"] && all.commits[1].who == "lia")
        #expect(all.text == "O motivo." && all.commitCount == 2 && !all.partial)
        #expect(all.fileCount == 2 && all.added == 3 && all.removed == 1)
    }

    @Test func aListOfFilesAtTheLimitIsOnlyAPart() throws {
        let files = (0..<300).map { "{\"filename\":\"\($0)\",\"additions\":1,\"deletions\":0}" }.joined(separator: ",")
        let row: CommitDetailsRow = try read("{\"commit\":{\"message\":\"tudo\"},\"files\":[\(files)]}")
        #expect(row.details.partial && row.details.commitCount == 1)
    }

    @Test func pullRequestStates() throws {
        func pull(_ fields: String) throws -> EventDetails {
            let row: PullDetailsRow = try read(
                "{\(fields),\"base\":{\"ref\":\"main\"},\"body\":null,\"changed_files\":4}")
            return row.details
        }
        #expect(try pull(#""state":"open","draft":true"#).pull == .draft)
        #expect(try pull(#""state":"open","draft":false"#).pull == .open)
        #expect(try pull(#""state":"closed","merged":true"#).pull == .merged)
        let closed = try pull(#""state":"closed","merged":false"#)
        #expect(closed.pull == .closed && closed.into == "main" && closed.fileCount == 4 && closed.text == nil)
    }

    @Test func onlyStraightPushesAreCompared() throws {
        func before(_ type: String) throws -> String? {
            let rows: [ActivityRow] = try read(
                """
                [{"id":7,"before":"000","after":"abc","ref":"refs/heads/x","timestamp":"2027-01-15T08:00:00Z",
                "activity_type":"\(type)","actor":{"login":"lia","type":"User"}}]
                """)
            return rows[0].event(repo: repo)?.before
        }
        #expect(try before("push") == "000" && before("pr_merge") == "000")
        #expect(try before("force_push") == nil && before("branch_creation") == nil)
    }

    @Test func jobsTellWhereTheyStopped() throws {
        let page: JobsPage = try read(
            """
            {"jobs":[{"name":"ok","status":"completed","conclusion":"success","started_at":"2027-01-15T08:00:00Z",
            "completed_at":"2027-01-15T08:01:30Z","steps":[]},
            {"name":"vai","status":"in_progress","started_at":"2027-01-15T08:00:00Z","completed_at":null,
            "steps":[{"name":"Tests","status":"in_progress"}]},
            {"name":"pulada","status":"completed","conclusion":"skipped","started_at":"2027-01-15T08:00:00Z",
            "completed_at":"2027-01-15T08:00:00Z"},
            {"name":"ruim","status":"completed","conclusion":"failure","steps":[
            {"name":"Set up job","status":"completed","conclusion":"success"},
            {"name":"Lint","status":"completed","conclusion":"failure"}]}]}
            """)
        let jobs = RunProgress(page).jobs
        #expect(Job.ordered(jobs).map(\.name) == ["ruim", "vai", "ok", "pulada"])
        #expect(jobs[0].step == nil && jobs[1].step == "Tests" && jobs[3].step == "Lint")
        #expect(jobs[0].duration(now: t0) == 90 && jobs[2].duration(now: t0) == nil && jobs[3].duration(now: t0) == nil)
        #expect(jobs[1].duration(now: jobs[1].startedAt!.addingTimeInterval(40)) == 40)
    }

    @Test func aRunTellsWhatItIsFor() throws {
        let page: RunsPage = try read(
            """
            {"workflow_runs":[{"id":7,"status":"queued","created_at":"2026-12-28T20:29:45Z","updated_at":"2026-12-28T20:42:40Z",
            "html_url":"https://github.com/dono/exemplo/actions/runs/7","display_title":"Tela nova","event":"schedule",
            "actor":{"login":"lia"}}]}
            """)
        #expect(page.runs[0].title == "Tela nova" && page.runs[0].who == "lia" && page.runs[0].cause == "agendada")
    }

    @Test func moments() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        #expect(Words.moment(t0, now: t0, calendar: calendar).hasPrefix("hoje às "))
        #expect(!Words.moment(t0, now: t0.addingTimeInterval(200_000), calendar: calendar).hasPrefix("hoje"))
        #expect(
            Words.count(1, "arquivo", "arquivos") == "1 arquivo"
                && Words.count(2, "arquivo", "arquivos") == "2 arquivos")
    }
}

private final class FakeDetails: DetailsSource, @unchecked Sendable {
    var answer: Result<EventDetails, FetchError> = .success(EventDetails())
    var asked: [String] = []
    func details(of event: TeamEvent) async throws -> EventDetails {
        asked.append(event.id)
        if Task.isCancelled { throw FetchError.unreachable }
        return try answer.get()
    }
}

@MainActor @Suite struct DetailsReaderTests {
    private let source = FakeDetails()

    @Test func aCommitIsReadOnceAndAPullRequestAgainWhenOld() async {
        let reader = DetailsReader(source: source)
        let push = event("a1")
        let pull = event("p1", "lia", .pullRequest)
        #expect(reader.state(of: push) == .reading)
        for later in [0.0, 30, 90] {
            await reader.read(push, now: t0.addingTimeInterval(later))
            await reader.read(pull, now: t0.addingTimeInterval(later))
        }
        #expect(source.asked == ["a1", "p1", "p1"])
    }

    @Test func anErrorCanBeTriedAgainAndNeverHidesWhatIsKnown() async {
        let reader = DetailsReader(source: source)
        let pull = event("p1", "lia", .pullRequest)
        source.answer = .failure(.offline)
        await reader.read(pull, now: t0)
        #expect(reader.state(of: pull) == .failed(.offline))
        source.answer = .success(EventDetails())
        await reader.read(pull, now: t0)
        source.answer = .failure(.offline)
        await reader.read(pull, now: t0.addingTimeInterval(90))
        #expect(reader.state(of: pull) == .ready(EventDetails()))
    }

    @Test func closingTheItemDoesNotLeaveAnError() async {
        let reader = DetailsReader(source: source)
        let push = event("a1")
        let view = Task { await reader.read(push) }
        view.cancel()
        await view.value
        #expect(reader.state(of: push) == .ready(EventDetails()))
    }

    @Test func doesNotKeepEverythingForever() async {
        let reader = DetailsReader(source: source)
        for i in 0...DetailsReader.keep { await reader.read(event("a\(i)"), now: t0.addingTimeInterval(Double(i))) }
        #expect(reader.state(of: event("a0")) == .reading && reader.state(of: event("a1")) != .reading)
    }
}
