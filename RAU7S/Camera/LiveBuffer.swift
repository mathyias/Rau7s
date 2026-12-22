/// The last moments before the shutter and the ones just after it, as one uninterrupted take.
/// A gap, a timestamp rollback or a second press can never join two different takes.
struct LiveBuffer<Frame> {
    struct Sample {
        let frame: Frame
        let time: Double
    }

    /// How much is kept before the shutter and recorded after it, in seconds.
    static var lead: Double { 1.5 }
    static var tail: Double { 1.5 }

    private var samples: [Sample] = []
    private var shutter: Double?

    var capturing: Bool { shutter != nil }
    /// Half a second is enough to press; whoever waits longer gets the whole lead.
    var ready: Bool {
        guard !capturing, let first = samples.first, let last = samples.last else { return false }
        return last.time - first.time >= 0.5
    }

    mutating func press() -> Bool {
        guard ready, let last = samples.last else { return false }
        shutter = last.time
        return true
    }

    mutating func append(_ frame: Frame, at time: Double) -> [Sample]? {
        guard time.isFinite else { return nil }
        if let last = samples.last, time <= last.time || time - last.time > 0.5 { self = LiveBuffer() }
        samples.append(Sample(frame: frame, time: time))
        guard let shutter else {
            samples.removeAll { time - $0.time > Self.lead }
            return nil
        }
        guard time - shutter >= Self.tail else { return nil }
        let take = samples
        self = LiveBuffer()
        return take
    }
}
