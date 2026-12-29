import Foundation
import Testing

@testable import BirdCore

@Suite struct AlertsTests {
    @Test func theOldYesOrNoIsKept() {
        #expect(FinishAlert(saved: nil, before: nil) == .always)
        #expect(FinishAlert(saved: nil, before: true) == .always)
        #expect(FinishAlert(saved: nil, before: false) == .never)
        #expect(FinishAlert(saved: "failures", before: false) == .failures)
        #expect(FinishAlert(saved: "de outra versão", before: false) == .never)
    }

    @Test func onlyFailuresLeavesOutTheRest() {
        let all: [Run.Outcome] = [.success, .failure, .cancelled, .other]
        #expect(all.map(FinishAlert.failures.wants) == [false, true, false, false])
        #expect(all.allSatisfy(FinishAlert.always.wants) && !all.contains(where: FinishAlert.never.wants))
    }

    @Test func quietHoursCrossMidnight() {
        let night = QuietHours(isOn: true, from: 22 * 60, to: 8 * 60)
        #expect(night.covers(minute: 22 * 60) && night.covers(minute: 0) && night.covers(minute: 8 * 60 - 1))
        #expect(!night.covers(minute: 8 * 60) && !night.covers(minute: 22 * 60 - 1))
        let lunch = QuietHours(isOn: true, from: 12 * 60, to: 13 * 60)
        #expect(lunch.covers(minute: 12 * 60 + 30) && !lunch.covers(minute: 13 * 60) && !lunch.covers(minute: 0))
    }

    @Test func quietHoursAtTheEdges() {
        #expect(!QuietHours(isOn: false, from: 0, to: 0).covers(minute: 0))
        #expect(QuietHours(isOn: true, from: 60, to: 60).covers(minute: 700))
        #expect(QuietHours(from: -60, to: 1500) == QuietHours(from: 23 * 60, to: 60))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        #expect(QuietHours.minute(of: Date(timeIntervalSince1970: 3661), calendar: calendar) == 61)
    }

    @Test func timesToPickFrom() {
        let halves = QuietHours.choices(with: 22 * 60)
        #expect(halves.count == 48 && halves.first == 0 && halves.last == 23 * 60 + 30)
        #expect(QuietHours.choices(with: 615).filter { (600...630).contains($0) } == [600, 615, 630])
        #expect([0, 485, 1410].map(QuietHours.clock) == ["00:00", "08:05", "23:30"])
    }
}
