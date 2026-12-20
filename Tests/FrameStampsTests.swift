import Foundation

@main
struct FrameStampsTests {
    static func main() {
        // The raw values are stored in Firestore and checked by firestore.rules: they must not change.
        precondition(FrameSlot.allCases.map(\.rawValue) == ["m2", "m1", "p1", "p2"])
        precondition(Stamp.allCases.map(\.rawValue) == ["eyes", "laugh", "really", "fire", "heart"])
        precondition(FrameSlot(index: 0) == .m2 && FrameSlot(index: 3) == .p2)
        precondition(FrameSlot(index: -1) == nil && FrameSlot(index: 4) == nil)
        precondition(FrameSlot.allCases.enumerated().allSatisfy { $0.element.index == $0.offset })
        precondition(Set(Stamp.allCases.map(\.symbol)).count == Stamp.allCases.count)
        let a = FrameStamp(author: Person(rawValue: "a"), slot: .m1, stamp: .eyes)
        precondition(a == FrameStamp(author: Person(rawValue: "a"), slot: .m1, stamp: .eyes))
        print("FrameStampsTests passed")
    }
}
