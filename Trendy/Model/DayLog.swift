import Foundation

/// How long the app was open on each of the last days. It is kept on this phone only.
struct DayLog: Codable, Equatable {
    private(set) var seconds: [String: Double] = [:]
    private static let kept = 30

    static func key(_ day: Date, _ calendar: Calendar = .current) -> String {
        let part = calendar.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", part.year ?? 0, part.month ?? 0, part.day ?? 0)
    }

    /// A stay that goes past midnight belongs to both days.
    mutating func add(from start: Date, to end: Date, _ calendar: Calendar = .current) {
        var from = start
        while from < end {
            guard let next = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: from)) else { break }
            seconds[Self.key(from, calendar), default: 0] += min(end, next).timeIntervalSince(from)
            from = next
        }
        for old in seconds.keys.sorted().dropLast(Self.kept) { seconds[old] = nil }
    }

    struct Day: Identifiable, Equatable {
        let date: Date
        let seconds: Double
        var id: Date { date }
    }

    /// The last seven days, today last.
    func week(_ now: Date = Date(), _ calendar: Calendar = .current) -> [Day] {
        (0..<7).reversed().compactMap { back in
            calendar.date(byAdding: .day, value: -back, to: calendar.startOfDay(for: now))
                .map { Day(date: $0, seconds: seconds[Self.key($0, calendar)] ?? 0) }
        }
    }

    /// For one day, counted over the days on which the app was open at all.
    static func usual(_ week: [Day]) -> Double {
        let open = week.filter { $0.seconds > 0 }
        return open.isEmpty ? 0 : open.reduce(0) { $0 + $1.seconds } / Double(open.count)
    }
}

/// Writes down how long the app is open.
@MainActor final class DayClock {
    static let shared = DayClock()
    private var since: Date?
    private var person: String?

    static func key(_ uid: String) -> String { "days-" + uid }

    private func read(_ uid: String) -> DayLog {
        UserDefaults.standard.data(forKey: Self.key(uid)).flatMap { try? JSONDecoder().decode(DayLog.self, from: $0) } ?? DayLog()
    }

    func run(_ uid: String?) {
        settle()
        person = uid
        since = uid == nil ? nil : Date()
    }

    /// Up to this moment.
    func log(of uid: String) -> DayLog {
        settle()
        return read(uid)
    }

    private func settle() {
        guard let person, let since else { return }
        let now = Date()
        var log = read(person)
        log.add(from: since, to: now)
        UserDefaults.standard.set(try? JSONEncoder().encode(log), forKey: Self.key(person))
        self.since = now
    }
}
