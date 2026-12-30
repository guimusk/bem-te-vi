import Testing

@testable import BirdCore

@MainActor @Suite struct TranslatorTests {
    @Test func whatATranslationWouldSpoilStaysOut() {
        #expect(Translator.cut("fix(cart): keep the items (#48)") == ("fix(cart): ", "keep the items", " (#48)"))
        #expect(Translator.cut("feat!: drop the old page") == ("feat!: ", "drop the old page", ""))
        #expect(Translator.cut("• Keeps the items") == ("• ", "Keeps the items", ""))
        #expect(Translator.cut("2. Then reads it") == ("2. ", "Then reads it", ""))
        #expect(Translator.cut("Tests: all pass") == ("", "Tests: all pass", ""))
        #expect(Translator.cut("(#48)") == ("", "", "(#48)"))
        #expect(Translator.cut("") == ("", "", ""))
    }

    @Test func onlyEnglishIsTranslated() {
        let texts = [
            "fix: keep the items (#4)", "Tela de pagamento nova", "develop", "bump the version\n\nbump the version",
        ]
        #expect(Translator.pieces(of: texts) == ["keep the items", "bump the version"])
        #expect(
            Translator.pieces(of: ["Corrige link quebrado no guia", "Ajusta o deploy da API", "", "12 34"]).isEmpty)
    }

    @Test func whatThePanelCutsIsNotTranslated() {
        let long = (1...30).map { "this is the line number \($0)" }.joined(separator: "\n")
        #expect(Translator.pieces(of: [long]).count == Translator.lines)
    }

    @Test func eachSentenceGoesBackToItsPlace() {
        let translator = Translator()
        let text = "fix(cart): keep the items (#48)\n\n• warn about the price\nTexto em português"
        let pieces = Translator.pieces(of: [text])
        #expect(translator.missing(pieces) == pieces)
        #expect(translator.translated(text) == text)
        translator.save("keep the items", as: " guarda os itens\n")
        #expect(translator.missing(pieces) == ["warn about the price"])
        translator.save("warn about the price", as: "avisa do preço")
        #expect(translator.missing(pieces).isEmpty)
        #expect(
            translator.translated(text)
                == "fix(cart): guarda os itens (#48)\n\n• avisa do preço\nTexto em português")
    }

    @Test func anEmptyAnswerKeepsTheSentence() {
        let translator = Translator()
        translator.save("keep the items", as: "  ")
        #expect(translator.missing(["keep the items"]).isEmpty)
        #expect(translator.translated("keep the items") == "keep the items")
    }

    @Test func theOldestOnesAreForgotten() {
        let translator = Translator()
        for number in 0...Translator.keep { translator.save("piece \(number)", as: "parte \(number)") }
        #expect(translator.missing(["piece 0", "piece 1"]) == ["piece 0"])
    }
}

@Suite struct ChangeSquaresTests {
    @Test func theSquaresFollowTheLines() {
        #expect(ChangeSquares.of(added: 1, removed: 1) == [.added, .removed, .empty, .empty, .empty])
        #expect(ChangeSquares.of(added: 0, removed: 0) == Array(repeating: .empty, count: 5))
        #expect(ChangeSquares.of(added: 57, removed: 0) == Array(repeating: .added, count: 5))
        #expect(ChangeSquares.of(added: 0, removed: 3) == [.removed, .removed, .removed, .empty, .empty])
        #expect(ChangeSquares.of(added: 50, removed: 50).filter { $0 == .empty }.isEmpty)
    }

    @Test func aFewLinesAmongManyStillShow() {
        #expect(ChangeSquares.of(added: 900, removed: 1).last == .removed)
        #expect(ChangeSquares.of(added: 1, removed: 900).first == .added)
    }
}
