@main
struct LiveBufferTests {
    static func main() {
        var buffer = LiveBuffer<Int>()
        precondition(!buffer.ready && !buffer.press())

        // Every speed of the camera gives one ordered take: the lead, the shutter and the tail.
        for fps in [5, 12, 24, 30] {
            var rolling = LiveBuffer<Int>()
            var takes: [[LiveBuffer<Int>.Sample]] = []
            let pressed = 4 * fps
            for frame in 0..<(8 * fps) {
                if frame == pressed { precondition(rolling.press() && !rolling.press() && rolling.capturing) }
                if let take = rolling.append(frame, at: Double(frame) / Double(fps)) { takes.append(take) }
            }
            precondition(takes.count == 1)
            let times = takes[0].map(\.time), frames = takes[0].map(\.frame)
            precondition(frames == Array(frames[0]...frames[frames.count - 1])) // nothing missing, nothing twice
            precondition(times[0] < 4 && 4 - times[0] < 1.5 + 2 / Double(fps))
            precondition(times[times.count - 1] >= 4 + 1.5 - 1 / Double(fps) - 0.001)
        }

        // A quick press is allowed after half a second and simply has a shorter lead.
        for frame in 0...6 { _ = buffer.append(frame, at: Double(frame) / 10) }
        precondition(buffer.ready && buffer.press() && !buffer.ready)

        // An interruption of the camera ends the take instead of joining two.
        precondition(buffer.append(7, at: 5) == nil && !buffer.capturing && !buffer.ready)
        for frame in 0...6 { _ = buffer.append(frame, at: 6 + Double(frame) / 10) }
        precondition(buffer.ready)
        precondition(buffer.append(8, at: 1) == nil && !buffer.ready)
        precondition(buffer.append(9, at: .nan) == nil)

        // A film takes the lead with it, and the buffer starts anew.
        var around = LiveBuffer<Int>()
        precondition(around.takeLead() == nil)
        for frame in 0...60 { _ = around.append(frame, at: Double(frame) / 30) }
        let lead = around.takeLead()!
        precondition(lead.last!.frame == 60 && lead.last!.time - lead[0].time <= 1.5 && !around.ready)
        // What came before the film and what came after it run on without a gap and without a step back.
        let after = (0...45).map { LiveBuffer<Int>.Sample(frame: 500 + $0, time: 17 + Double($0) / 30) }
        let joined = LiveBuffer<Int>.join(lead, after)
        precondition(joined.count == lead.count + after.count)
        for (a, b) in zip(joined, joined.dropFirst()) { precondition(b.time > a.time && b.time - a.time < 0.04) }
        precondition(LiveBuffer<Int>.join([], after).count == after.count && LiveBuffer<Int>.join(lead, []).count == lead.count)
        // The moment around a film is longer, and needs a second before the button may be pressed.
        var long = LiveBuffer<Int>(.film)
        for frame in 0..<30 { _ = long.append(frame, at: Double(frame) / 30) }
        precondition(!long.ready)
        for frame in 30...150 { _ = long.append(frame, at: Double(frame) / 30) }
        let before = long.takeLead()!
        precondition(before.last!.time - before[0].time > 2.4 && before.last!.time - before[0].time <= 2.5)
        precondition(FilmLimits.longest + MomentSpan.film.lead + MomentSpan.film.tail == 20)
        // The parts of the recording are found again, also for the first films with their short moment.
        precondition(MomentSpan.split(of: 5, film: true) == 2.5 && MomentSpan.split(of: 3.5, film: true) == 1)
        precondition(MomentSpan.split(of: 3, film: true) == 1.5 && MomentSpan.split(of: 3, film: false) == 1.5)
        precondition(MomentSpan.split(of: 1, film: false) == 0)
        print("LiveBufferTests passed")
    }
}
