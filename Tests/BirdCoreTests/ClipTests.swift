import Foundation
import Testing

@testable import BirdCore

@Suite struct ClipTests {
    private func event(_ kind: TeamEvent.Kind, _ title: String?, _ path: String = "pull/7") -> TeamEvent {
        TeamEvent(
            id: "1", repo: "aurora/aurora-web", who: "lia", kind: kind, date: .now, branch: "feat/carrinho",
            commit: nil, title: title, url: URL(string: "https://github.com/aurora/aurora-web/\(path)")!)
    }
    private func details(_ text: String?, files: Int = 7) -> EventDetails {
        var all = EventDetails()
        all.text = text
        (all.fileCount, all.added, all.removed) = (files, 184, 42)
        return all
    }

    @Test func aPullRequestToPassOn() {
        #expect(
            Clip.note(event(.pullRequest, "Carrinho lembra os itens"), details("Guarda por 30 dias.\n\n• Avisa")) == """
                Carrinho lembra os itens
                lia abriu em aurora-web, +184 −42 em 7 arquivos
                Guarda por 30 dias.
                • Avisa
                https://github.com/aurora/aurora-web/pull/7
                """)
    }
    @Test func aMergeLinksToItsPullRequest() {
        let merge = event(.merge, "Carrinho lembra os itens (#12)", "commit/abc")
        #expect(Clip.link(merge).absoluteString == "https://github.com/aurora/aurora-web/pull/12")
        #expect(
            Clip.note(merge, details(nil, files: 1)).contains("lia fez merge em aurora-web, +184 −42 em 1 arquivo\n"))
        // Without the number, the commit is all there is.
        #expect(Clip.link(event(.merge, "Volta (#12) ao início", "commit/abc")).path().hasSuffix("commit/abc"))
    }
    @Test func worksBeforeTheDetailsArrive() {
        #expect(
            Clip.note(event(.pullRequest, nil), nil)
                == "feat/carrinho\nlia abriu em aurora-web\nhttps://github.com/aurora/aurora-web/pull/7")
    }
    @Test func aLongDescriptionIsCut() {
        let line = String(repeating: "palavra ", count: 20).trimmingCharacters(in: .whitespaces)
        let whole = Clip.note(event(.pullRequest, "T"), details([line, line, line].joined(separator: "\n")))
        #expect(whole.split(separator: "\n").count == 5, "two whole lines fit")
        let one = Clip.note(event(.pullRequest, "T"), details([line, line, line].joined(separator: " ")))
        #expect(one.contains("palavra…\n") && one.count < 450)
    }
    @Test func onlyWhatIsWorthPassingOn() {
        #expect(Clip.offers(event(.merge, nil)) && Clip.offers(event(.pullRequest, nil)))
        #expect(!Clip.offers(event(.push, nil)) && !Clip.offers(event(.branch, nil)))
    }
}
