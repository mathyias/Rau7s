/// The most recent frame at shutter time becomes the public photo's source.
/// A gap, timestamp rollback or second press can never join two different takes.
struct ShutterBuffer<Frame> {
    private struct Sample {
        let frame: Frame
        let time: Double
    }

    private let interval = 0.18
    private var history: [Sample] = []
    private var take: [Sample] = []

    var capturing: Bool { !take.isEmpty }
    var ready: Bool { !capturing && leadingFrames != nil }

    private var leadingFrames: [Sample]? {
        guard let center = history.last,
              let previous = history.last(where: { center.time - $0.time >= interval }),
              let first = history.last(where: { previous.time - $0.time >= interval })
        else { return nil }
        return [first, previous, center]
    }

    mutating func press() -> Bool {
        guard !capturing, let leadingFrames else { return false }
        take = leadingFrames
        history.removeAll()
        return true
    }

    mutating func append(_ frame: Frame, at time: Double) -> [Frame]? {
        guard time.isFinite else { return nil }
        if let latest = take.last ?? history.last {
            let elapsed = time - latest.time
            if elapsed < 0 || elapsed > 0.37 {
                self = ShutterBuffer()
            } else if capturing {
                guard elapsed >= interval else { return nil }
                take.append(Sample(frame: frame, time: time))
                guard take.count == 5 else { return nil }
                let frames = take.map(\.frame)
                self = ShutterBuffer()
                return frames
            } else if elapsed < 0.08 {
                return nil
            }
        }
        // At most ten copies, including room for slower previews in low light.
        history.removeAll { time - $0.time > 0.75 }
        history.append(Sample(frame: frame, time: time))
        return nil
    }
}
