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
        print("LiveBufferTests passed")
    }
}
