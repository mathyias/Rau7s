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

    /// A film begins: gives away what was kept before it.
    mutating func takeLead() -> [Sample]? {
        guard ready else { return nil }
        let lead = samples
        self = LiveBuffer()
        return lead
    }

    /// The moment before a film and the one after it, put together as one recording. The film itself lies between them,
    /// so the second part is moved up to follow the first like the next frame would.
    static func join(_ before: [Sample], _ after: [Sample]) -> [Sample] {
        guard let last = before.last, let first = after.first else { return before + after }
        let shift = last.time + 1.0 / 30 - first.time
        return before + after.map { Sample(frame: $0.frame, time: $0.time + shift) }
    }
}

/// How long a film may be, in seconds.
enum FilmLimits {
    static let shortest = 1.0
    static let longest = 15.0
}
