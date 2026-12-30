import Foundation
import Testing

@testable import BirdCore

private let start = Date(timeIntervalSince1970: 1_800_000_000)

@Suite struct SoundTests {
    private let now = SoundRules.Answer.sound(after: 0)

    private func ask(
        _ rules: inout SoundRules, _ after: Double, _ cue: Cue = .commit, _ works: Set<String> = ["a"],
        on: Bool = true, call: Bool = false
    ) -> SoundRules.Answer {
        rules.ask(cue, works: works, now: start.addingTimeInterval(after), soundOn: on, inCall: call)
    }

    /// Six moments, six recordings: none missing and none standing in for another.
    @Test func eachMomentHasASoundOfItsOwn() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let sounds = try Cue.allCases.map { try Data(contentsOf: root.appending(path: "Resources/\($0.file)")) }
        #expect(sounds.count == 6 && Set(sounds).count == sounds.count)
    }

    @Test func sameWorkIsHeardOnceInFiveMinutes() {
        var rules = SoundRules()
        // Reads every minute, as in real use.
        #expect([0, 60, 120, 180].map { ask(&rules, $0) } == [now, .quiet, .quiet, .quiet])
        #expect(ask(&rules, 301) == now)
    }
    @Test func theSameWorkIsHeardAgainWhenItMovesOn() {
        var rules = SoundRules()
        #expect(ask(&rules, 0) == now)
        #expect(ask(&rules, 60, .pull) == now)
        #expect(ask(&rules, 120) == .quiet, "a fix to a pull request just announced")
        #expect(ask(&rules, 180, .merge) == now)
    }
    @Test func someoneElseIsStillHeard() {
        var rules = SoundRules()
        #expect(ask(&rules, 0) == now)
        #expect(ask(&rules, 5, .commit, ["b"]) == .quiet)
        #expect(ask(&rules, 60, .commit, ["a", "b"]) == now)
    }
    @Test func whatMattersMoreWaitsForItsTurn() {
        var rules = SoundRules()
        #expect(ask(&rules, 0, .merge) == now)
        #expect(ask(&rules, 1, .failed, []) == .sound(after: 2))
        // Before the failure is heard, and right after it.
        #expect(ask(&rules, 2, .passed, []) == .quiet)
        #expect(ask(&rules, 10, .passed, []) == .quiet)
        #expect(ask(&rules, 24, .passed, []) == now)
    }
    @Test func eachRunIsNews() {
        var rules = SoundRules()
        #expect([0, 5, 21, 42].map { ask(&rules, $0, .started, []) } == [now, .quiet, now, now])
    }
    @Test func quietInCallsAndWhenTurnedOff() {
        var rules = SoundRules()
        #expect(ask(&rules, 0, call: true) == .quiet)
        #expect(ask(&rules, 0, on: false) == .quiet)
        // Staying quiet doesn't use up the turn.
        #expect(ask(&rules, 0) == now)
    }
    @Test func clockGoingBackDoesNotMuteForever() {
        var rules = SoundRules()
        _ = ask(&rules, 0)
        #expect(ask(&rules, -3600) == now)
    }

    @Test func fromTheLeastToTheMostImportant() {
        #expect([Cue.failed, .started, .merge, .passed, .pull, .commit].sorted() == Cue.allCases)
        #expect(Cue.allCases.max() == .failed)
    }
    @Test func eachEndHasItsSound() {
        func run(_ status: String, _ conclusion: String?) -> Run {
            Run(
                runID: 1, repo: "a/b", workflow: "CI", branch: "main", status: status, conclusion: conclusion,
                startedAt: start, updatedAt: start, url: URL(string: "https://github.com")!)
        }
        #expect(run("queued", nil).cue == .started && run("in_progress", nil).cue == .started)
        #expect(run("completed", "success").cue == .passed && run("completed", "timed_out").cue == .failed)
        #expect(run("completed", "cancelled").cue == nil && run("completed", "skipped").cue == nil)
    }
    @Test func theOldSwitchIsKept() {
        #expect(MutedCues.read(saved: nil, teamSound: nil).isEmpty)
        #expect(MutedCues.read(saved: nil, teamSound: false) == [.commit, .pull, .merge])
        #expect(MutedCues.read(saved: ["failed", "de outra versão"], teamSound: false) == [.failed])
        #expect(MutedCues.read(saved: MutedCues.names([.pull, .started]), teamSound: nil) == [.pull, .started])
    }
}
