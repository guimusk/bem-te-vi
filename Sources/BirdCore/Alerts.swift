import Foundation

/// Which ends of runs are worth a notification.
public enum FinishAlert: String, CaseIterable, Sendable {
    case always, failures, never

    /// Earlier versions kept only a yes or no.
    public init(saved: String?, before: Bool?) {
        self = saved.flatMap(Self.init) ?? (before == false ? .never : .always)
    }

    public func wants(_ outcome: Run.Outcome) -> Bool {
        switch self {
        case .always: true
        case .failures: outcome == .failure
        case .never: false
        }
    }
}

/// Hours of the day without sound. Notifications still show up.
public struct QuietHours: Sendable, Equatable {
    public static let day = 24 * 60

    public var isOn: Bool
    /// Minutes since midnight.
    public var from: Int, to: Int

    public init(isOn: Bool = false, from: Int = 22 * 60, to: Int = 8 * 60) {
        self.isOn = isOn
        self.from = Self.wrapped(from)
        self.to = Self.wrapped(to)
    }

    /// The end is out: from 22:00 to 8:00, at 8:00 the bird sings again. Two equal times mean the whole day.
    public func covers(minute: Int) -> Bool {
        guard isOn else { return false }
        if from == to { return true }
        return from < to ? (from..<to).contains(minute) : minute >= from || minute < to
    }

    public func covers(_ date: Date, calendar: Calendar = .current) -> Bool {
        covers(minute: Self.minute(of: date, calendar: calendar))
    }

    public static func minute(of date: Date, calendar: Calendar = .current) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    /// The half hours of the day to pick from, plus a time set some other way, so it doesn't vanish from the list.
    public static func choices(with minute: Int) -> [Int] {
        let halves = Array(stride(from: 0, to: day, by: 30))
        return halves.contains(minute) ? halves : (halves + [minute]).sorted()
    }

    public static func clock(_ minute: Int) -> String {
        func two(_ number: Int) -> String { number < 10 ? "0\(number)" : "\(number)" }
        return "\(two(minute / 60)):\(two(minute % 60))"
    }

    private static func wrapped(_ minute: Int) -> Int { ((minute % day) + day) % day }
}

/// Whose GitHub login the app is using, and whether it works.
public enum Account: Sendable, Equatable {
    case checking
    case ready(String)
    case failed(FetchError)
}
