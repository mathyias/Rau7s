import Foundation

@main
struct DayLogTests {
    private static func check(_ value: Bool, line: UInt = #line) { precondition(value, "line \(line)") }

    static func main() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let midnight = Date(timeIntervalSince1970: 86_400 * 100)
        var log = DayLog()
        // A stay over midnight is shared out.
        log.add(from: midnight.addingTimeInterval(-60), to: midnight.addingTimeInterval(120), calendar)
        log.add(from: midnight.addingTimeInterval(600), to: midnight.addingTimeInterval(630), calendar)
        let week = log.week(midnight.addingTimeInterval(4000), calendar)
        check(week.count == 7 && week[6].seconds == 150 && week[5].seconds == 60 && week[0].seconds == 0)
        check(DayLog.usual(week) == 105)
        check(DayLog.usual(DayLog().week(midnight, calendar)) == 0)
        // A clock that was put back counts nothing.
        let before = log
        log.add(from: midnight, to: midnight.addingTimeInterval(-50), calendar)
        check(log == before)
        // Only the last thirty days are kept.
        for day in 1...40 { log.add(from: midnight.addingTimeInterval(86_400 * Double(day)), to: midnight.addingTimeInterval(86_400 * Double(day) + 5), calendar) }
        check(log.seconds.count == 30)
        print("DayLog tests passed")
    }
}
