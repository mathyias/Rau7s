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
        let duo = FeedLayout(size: CGSize(width: 382, height: 468), regular: false, accessibility: false)
        precondition(!duo.split && !duo.scrollDetails)
        for size in [CGSize(width: 435, height: 640), CGSize(width: 390, height: 850),
                     CGSize(width: 440, height: 956)] {
            let page = CGSize(width: size.width, height: size.height - 140)
            precondition(!FeedLayout(size: page, regular: false, accessibility: false).split)
        }
        let unfolded = CGSize(width: 850 - 60, height: 690 - 140)
        precondition(FeedLayout(size: unfolded, regular: true, accessibility: false).split)
        // The first row of a page keeps clear of the rounded frame once the screen is wide.
        precondition(FeedLayout.margin(forWidth: 390) == 12 && FeedLayout.margin(forWidth: 790) == 24)
        let six = ["a", "b", "c", "d", "e", "f"]
        precondition(AdPlaces.weave(six, every: 2, on: true) == ["a", "b", "ad-0", "c", "d", "ad-1", "e", "f"])
        precondition(AdPlaces.weave(six, every: 6, on: true) == six && AdPlaces.weave(six, every: 2, on: false) == six)
        precondition(AdPlaces.number("ad-3") == 3 && AdPlaces.number("a") == nil)
        print("FeedLayoutTests passed")
    }
}
