import Foundation

/// The moment of the day: once a day, at the same time for everybody, the app asks for a photo of what is going on
/// right now. The time is worked out from the date alone, so every phone knows it without asking a server, and nobody
/// has to send anything: each phone reminds its owner by itself.
enum DailyMoment {
    /// How long after the signal a photo still belongs to the moment.
    static let window: TimeInterval = 2 * 3600

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Warsaw") ?? TimeZone(secondsFromGMT: 3600)!
        return calendar
    }()

    /// The day as a number, 20261222. The signal comes between 10:00 and 20:00 in Warsaw and the window closes before
    /// 22:00, so it is always the same date in UTC, which is what the security rules compare it with.
    static func key(for date: Date) -> Int {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return (parts.year ?? 0) * 10000 + (parts.month ?? 0) * 100 + (parts.day ?? 0)
    }

    /// When the signal comes on the day of the date.
    static func start(on date: Date) -> Date {
        // Mixes the bits of the day, so that neighbouring days have nothing in common.
        var value = UInt64(key(for: date)) &* 0x9E37_79B9_7F4A_7C15
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        value ^= value >> 31
        let minute = Int(value % 600)
        return calendar.date(bySettingHour: 10 + minute / 60, minute: minute % 60, second: 0, of: date) ?? date
    }

    /// The end of the window when the moment is on right now, or nil.
    static func end(ifOnAt now: Date) -> Date? {
        let begin = start(on: now)
        let end = begin.addingTimeInterval(window)
        return now >= begin && now < end ? end : nil
    }

    /// The next signals, one a day.
    static func upcoming(after now: Date, count: Int) -> [Date] {
        (0...count).compactMap { calendar.date(byAdding: .day, value: $0, to: now) }
            .map { start(on: $0) }.filter { $0 > now }.prefix(count).map { $0 }
    }
}
