/// How much of the raw moment belongs to a picture, in seconds.
struct MomentSpan {
    /// Kept from before the shutter, recorded after it, and the least there has to be before it may be pressed.
    let lead: Double
    let tail: Double
    let least: Double

    static let photo = MomentSpan(lead: 1.5, tail: 1.5, least: 0.5)
    /// Fifteen seconds of film and the moment on both sides of it make twenty.
    static let film = MomentSpan(lead: 2.5, tail: 2.5, least: 1)

    /// Where in a recording of this length the part before ends and the part after begins. The part after is always whole,
    /// only the one before can be shorter. The first films had the short moment of a photo around them: at most three
    /// seconds, and a longer one has at least three and a half.
    static func split(of length: Double, film: Bool) -> Double {
        max(0, length - (film && length > 3.3 ? Self.film : photo).tail)
    }
}

/// The last moments before the shutter and the ones just after it, as one uninterrupted take.
/// A gap, a timestamp rollback or a second press can never join two different takes.
struct LiveBuffer<Frame> {
    struct Sample {
        let frame: Frame
        let time: Double
    }

    let span: MomentSpan
    private var samples: [Sample] = []
    private var shutter: Double?

    init(_ span: MomentSpan = .photo) { self.span = span }

    var capturing: Bool { shutter != nil }
    /// A short while is enough to press; whoever waits longer gets the whole lead.
    var ready: Bool {
        guard !capturing, let first = samples.first, let last = samples.last else { return false }
        return last.time - first.time >= span.least
    }

    mutating func press() -> Bool {
        guard ready, let last = samples.last else { return false }
        shutter = last.time
        return true
    }

    mutating func append(_ frame: Frame, at time: Double) -> [Sample]? {
        guard time.isFinite else { return nil }
        if let last = samples.last, time <= last.time || time - last.time > 0.5 { self = LiveBuffer(span) }
        samples.append(Sample(frame: frame, time: time))
        guard let shutter else {
            samples.removeAll { time - $0.time > span.lead }
            return nil
        }
        guard time - shutter >= span.tail else { return nil }
        let take = samples
        self = LiveBuffer(span)
        return take
    }

    /// A film begins: gives away what was kept before it.
    mutating func takeLead() -> [Sample]? {
        guard ready else { return nil }
        let lead = samples
        self = LiveBuffer(span)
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
