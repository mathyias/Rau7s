import Foundation

/// The four neighbouring RAULS frames a stamp can be left on (the main photo has none): -2, -1, +1, +2.
enum FrameSlot: String, CaseIterable {
    case m2, m1, p1, p2

    /// The slot of the frame at this place in the film (0...3, the way `frames` is ordered), or nil.
    init?(index: Int) {
        guard FrameSlot.allCases.indices.contains(index) else { return nil }
        self = FrameSlot.allCases[index]
    }

    var index: Int { FrameSlot.allCases.firstIndex(of: self) ?? 0 }
    var label: String {
        switch self {
        case .m2: return "−2"
        case .m1: return "−1"
        case .p1: return "+1"
        case .p2: return "+2"
        }
    }
}

/// A short, fixed set of stamps: nothing typed, so nothing to moderate.
enum Stamp: String, CaseIterable, Identifiable {
    case eyes, laugh, really, fire, heart

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .eyes: return "👀"
        case .laugh: return "😂"
        case .really: return "🤨"
        case .fire: return "🔥"
        case .heart: return "❤️"
        }
    }
    var title: String {
        switch self {
        case .eyes: return String(localized: "Patrzę")
        case .laugh: return String(localized: "Śmiech")
        case .really: return String(localized: "Serio?")
        case .fire: return String(localized: "Ogień")
        case .heart: return String(localized: "Serce")
        }
    }
}

/// One person's stamp on one neighbouring frame of a post.
struct FrameStamp: Hashable {
    let author: Person
    let slot: FrameSlot
    let stamp: Stamp
}
