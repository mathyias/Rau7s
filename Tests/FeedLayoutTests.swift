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
        // The portrait reference is 870:1280. Reserve the right rail
        // before deciding whether a second content pane fits.
        // Duo folded: the system strip shows up as a trailing inset.
        precondition(FeedLayout.sideControls(CGSize(width: 435, height: 640), trailingInset: 60))
        // Duo unfolded and other wide screens need no inset to get the side column.
        for size in [CGSize(width: 850, height: 690), CGSize(width: 874, height: 402), CGSize(width: 1024, height: 768)] {
            precondition(FeedLayout.sideControls(size))
        }
        for size in [CGSize(width: 435, height: 640), CGSize(width: 390, height: 850),
                     CGSize(width: 440, height: 956)] {
            precondition(!FeedLayout.sideControls(size), "portrait phones keep the bottom bar")
            let page = CGSize(width: size.width, height: size.height - 140)
            precondition(!FeedLayout(size: page, regular: false, accessibility: false).split)
        }
        let unfolded = CGSize(width: 850 - 60, height: 690 - 140)
        precondition(FeedLayout(size: unfolded, regular: true, accessibility: false).split)
        precondition(!FeedLayout.sideControls(CGSize(width: 320, height: 640), trailingInset: 60))
        precondition(!FeedLayout.sideControls(CGSize(width: 700, height: 315)))
        print("FeedLayoutTests passed")
    }
}
