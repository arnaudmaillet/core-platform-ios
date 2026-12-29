import Testing
import UIKit
@testable import DesignSystem

/// An animated icon on a glyph a view draws itself (#3179): the reader's
/// comments item (`StretchedBarLabel`) and a selector's tabs, in the header's
/// row and in the bar's strip.
@MainActor
struct AnimatedGlyphIconTests {
    private let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 400))
    private static let tabs = [
        SelectorTab(title: "Posts", symbol: .postsGrid), SelectorTab(title: "Liked", symbol: .like),
        SelectorTab(title: "Reposts", symbol: .repost), SelectorTab(title: "Demo", symbol: .gallery),
    ]

    private func show<View: UIView>(_ view: View, height: CGFloat = 44) -> View {
        view.frame = CGRect(x: 0, y: 100, width: 390, height: height)
        window.addSubview(view)
        window.isHidden = false
        window.layoutIfNeeded()
        return view
    }

    // MARK: The comments item

    private func comments(_ action: @escaping () -> Void = {}) -> StretchedBarLabel {
        let label = StretchedBarLabel(title: "12", image: AppSymbol.commentOpen.image(), ink: .label, action: action)
        label.animate(.openComments)
        return show(label)
    }

    @Test func aTapMovesTheGlyphAndDoesItsWork() {
        var taps = 0
        let label = comments { taps += 1 }
        let size = label.intrinsicContentSize
        #expect(!label.debugGlyphMoves)
        label.debugTap()
        #expect(label.debugGlyphMoves && taps == 1, "the action waits for nothing")
        #expect(label.intrinsicContentSize == size, "the item changes size as its glyph moves")
        label.debugTap()
        #expect(label.debugGlyphMoves && taps == 2)
    }

    /// The loader wins at once, and the glyph it hands back is still.
    @Test func theLoaderEndsTheMotion() {
        let label = comments()
        let still = label.image
        label.debugTap()
        label.isBusy = true
        #expect(!label.debugGlyphMoves && label.image === still)
        #expect(label.debugLoaderSize != nil)
        label.debugTap()
        #expect(!label.debugGlyphMoves, "a busy item is not tapped")
        label.isBusy = false
        #expect(!label.debugGlyphMoves && label.debugLoaderSize == nil)
        // Busy from the tap's own action: the loader, no first image of a motion.
        do {
            var label: StretchedBarLabel?
            label = comments { label?.isBusy = true }
            label?.debugTap()
            #expect(label?.debugGlyphMoves == false)
        }
    }

    @Test func anotherGlyphIsShownAtOnce() {
        let label = comments()
        label.debugTap()
        let other = AppSymbol.comment.image()
        label.image = other
        #expect(!label.debugGlyphMoves && label.image === other)
    }

    /// A tap whose state is a new item (the sound sheet's Save): the new one
    /// plays the passage from the state it leaves, once, as the bar takes it.
    @Test func aNewItemPlaysThePassageOnceItIsInTheBar() {
        func save(_ saved: Bool, _ previous: StretchedBarLabel?) -> StretchedBarLabel {
            let label = StretchedBarLabel(title: "Save", image: SaveStar.image(saved: saved), ink: .label, action: {})
            label.animate(.star, isOn: saved, onInk: SaveStar.tint, inPlaceOf: previous)
            return label
        }
        let old = show(save(false, nil))
        let untapped = show(save(true, old))
        #expect(!untapped.debugGlyphMoves, "a state from elsewhere moves nothing")
        old.debugTap()
        #expect(!old.debugGlyphMoves, "the old item keeps its glyph")
        let label = save(true, old)
        let still = label.image
        #expect(!label.debugGlyphMoves, "it moves before anyone sees it")
        _ = show(label)
        #expect(label.debugGlyphMoves && label.image === still)
        label.removeFromSuperview()
        label.isBusy = true
        label.isBusy = false
        _ = show(label)
        #expect(!label.debugGlyphMoves, "shown again, it plays again")
    }

    // MARK: A selector's tabs

    @Test func aTappedTabMovesAndASelectionInCodeDoesNot() {
        let row = show(UnderlineTabRow(tabs: Self.tabs))
        row.tapFlies = { false }
        row.select(2)
        row.setProgress(1)
        #expect(row.debugMovingIcon == nil, "a selection made in code moved an icon")
        row.debugTap(2)
        #expect(row.debugMovingIcon == 2)
        row.debugTap(3)
        #expect(row.debugMovingIcon == 2, "a tab with no drawing stays still")

        let bar = show(PagedTabBar(titles: Self.tabs.map(\.title)), height: 48)
        bar.setTabs(Self.tabs)
        window.layoutIfNeeded()
        bar.select(1)
        bar.setProgress(2)
        #expect(bar.debugMovingIcon == nil)
        bar.debugSimulateTap(at: 0)
        #expect(bar.debugMovingIcon == 0)
    }

    /// Both faces, and the lens's copy of them, at the same image: the copy is
    /// asked for again at each one, once the glyphs are laid out.
    @Test func bothFacesMoveAlikeAndTheLensIsTold() throws {
        let clock = AnimatedIconTests.HandClock()
        let fill = UIImageView(), outline = UIImageView()
        _ = show(fill)
        window.addSubview(outline)
        let icon = AnimatedIcon(.reposts, role: .control, clock: clock)
        icon.reducesMotion = { false }
        var told = 0, rested = 0
        let glyph = AnimatedGlyphIcon(icon: icon, on: fill, outline: outline, configuration: { .init(pointSize: 15) }, rest: { rested += 1 })
        glyph.onImage = { told += 1 }
        glyph.tapped()
        for turn in 1 ... 3 {
            clock.step(8)
            #expect(told == turn + 1 && fill.image != nil && outline.image != nil)
            #expect(fill.image?.renderingMode == .alwaysTemplate, "the view's own ink")
        }
        // Tapped again halfway (#3221): both faces and the copy at image 0.
        glyph.tapped()
        #expect(icon.playhead == 0 && told == 5 && rested == 0)
        clock.step(48)
        #expect(rested == 1 && told == 6, "the copy keeps the last moving image")
    }

    /// One touch starts the icon once, though it also selects the tab and
    /// brings its page (#3221); the next touch starts it again.
    @Test func oneTouchStartsATabsIconOnce() {
        let row = show(UnderlineTabRow(tabs: Self.tabs))
        row.tapFlies = { false }
        row.debugTap(2)
        for progress in [0.5, 1.2, 2] { row.setProgress(progress) }
        row.select(2)
        #expect(row.debugIconStarts(at: 2) == 1)
        row.debugTap(2)
        #expect(row.debugIconStarts(at: 2) == 2, "a tap on the tab already shown")

        let bar = show(PagedTabBar(titles: Self.tabs.map(\.title)), height: 48)
        bar.setTabs(Self.tabs)
        window.layoutIfNeeded()
        bar.debugSimulateTap(at: 1)
        for progress in [0.5, 1] { bar.setProgress(progress) }
        bar.select(1)
        #expect(bar.debugIconStarts(at: 1) == 1)
        bar.debugSimulateTap(at: 1)
        #expect(bar.debugIconStarts(at: 1) == 2)
    }
}
