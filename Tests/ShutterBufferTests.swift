@main
struct ShutterBufferTests {
    static func main() {
        var buffer = ShutterBuffer<Int>()
        precondition(!buffer.ready && !buffer.press())

        // A rolling preview should keep only the current moment.
        for frame in 0...100 {
            precondition(buffer.append(frame, at: Double(frame) / 10) == nil)
        }
        precondition(buffer.ready && buffer.press() && !buffer.press())
        precondition(!buffer.ready && buffer.capturing)
        for frame in 101...103 {
            precondition(buffer.append(frame, at: Double(frame) / 10) == nil)
        }
        let frames = buffer.append(104, at: 10.4)
        precondition(frames == [96, 98, 100, 102, 104])
        precondition(!buffer.ready && !buffer.capturing && !buffer.press())

        // Camera interruptions must not expose stale frames in a new take.
        for time in [20.0, 20.2, 20.4] { _ = buffer.append(0, at: time) }
        precondition(buffer.press())
        precondition(buffer.append(1, at: 21.0) == nil && !buffer.capturing)
        for time in [21.2, 21.4] { _ = buffer.append(1, at: time) }
        precondition(buffer.ready)
        precondition(buffer.append(2, at: 10.0) == nil && !buffer.ready)
        precondition(buffer.append(3, at: .nan) == nil && !buffer.ready)

        // A slow camera must still produce exactly one ordered sequence per tap.
        for fps in [5, 6, 12, 15, 24, 30, 60] {
            var rolling = ShutterBuffer<Int>()
            var completed: [Int] = []
            for frame in 0..<(5 * fps) {
                if frame == 3 * fps { precondition(rolling.press()) }
                if let result = rolling.append(frame, at: Double(frame) / Double(fps)) {
                    completed += result
                }
            }
            precondition(completed.count == 5 && completed == completed.sorted())
            precondition(completed[2] < 3 * fps && completed[3] >= 3 * fps)
        }
        print("ShutterBufferTests passed")
    }
}
