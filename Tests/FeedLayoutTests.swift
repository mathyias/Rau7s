import Foundation

@main
struct FeedLayoutTests {
    static func main() {
        for (w, h, regular, expected) in [(320, 420, false, false), (390, 650, false, false),
                                         (520, 670, false, false), (624, 720, true, true),
                                         (680, 660, false, true), (810, 280, false, true),
                                         (960, 840, true, true), (1366, 810, true, true)] {
            let size = CGSize(width: CGFloat(w), height: CGFloat(h))
            let layout = FeedLayout(size: size, regular: regular, accessibility: false)
            precondition(layout.split == expected)
            if expected {
                precondition(layout.panel <= 460 && layout.panel >= 260)
                precondition(layout.width - layout.panel - layout.inset * 2 - layout.gap >= 210)
            }
            precondition(FeedLayout(size: size, regular: regular, accessibility: true).scrollDetails)
        }
        print("FeedLayoutTests passed")
    }
}
