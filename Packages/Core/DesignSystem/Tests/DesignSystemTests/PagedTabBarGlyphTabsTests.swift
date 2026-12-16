import Testing
import UIKit
@testable import DesignSystem

/// The bar's strip with glyphs (#2953): the profile's selector past the
/// threshold wears the same tabs as its header's row — each segment its
/// glyph, the selected one its title too, unfolding with the pages — with
/// its pill marking the selection. Never equal slots: the segments spread
/// with equal air when they fit with the widest title out, and scroll at
/// their own widths when not.
@MainActor
struct PagedTabBarGlyphTabsTests {
    private static let tabs: [SelectorTab] = [
        SelectorTab(title: "Posts", symbol: .postsGrid),
        SelectorTab(title: "Channels", symbol: .megaphone),
        SelectorTab(title: "Reposts", symbol: .repost),
        SelectorTab(title: "Tagged", symbol: .tag),
    ]

    /// A strip spanning `width`, as the bar's ceiling spreads it.
    private func strip(_ tabs: [SelectorTab] = tabs, width: CGFloat) -> PagedTabBar {
        let bar = PagedTabBar(titles: [], style: .navigationTitle)
        bar.setTabs(tabs)
        bar.fillsWidth = true
        bar.frame = CGRect(x: 0, y: 0, width: width, height: PagedTabBar.Style.navigationTitle.height)
        bar.layoutIfNeeded()
        bar.setProgress(0)
        bar.layoutIfNeeded()
        return bar
    }

    @Test func theSelectedSegmentIsItsGlyphAndTitleTheOthersTheirGlyph() {
        let bar = strip(width: 300)
        let widths = bar.debugSegmentNaturalWidths
        #expect(widths.count == 4)
        #expect(widths[0] > widths[1] + 20, "Posts shows no title: \(widths)")
        #expect(abs(widths[1] - widths[3]) < 1, "two folded glyphs differ: \(widths)")
        #expect(bar.currentTitles == Self.tabs.map(\.title))
    }

    /// Fits: the segments spread across the glass with the same air each,
    /// never in equal slots.
    @Test func segmentsThatFitSpreadWithEqualAir() {
        let bar = strip(width: 300)
        #expect(bar.debugRowArrangement == "naturalsSpread", "\(bar.debugRowArrangement)")
        let frames = bar.debugSegmentFrames, natural = bar.debugSegmentNaturalWidths
        let extras = zip(frames, natural).map { $0.width - $1 }
        #expect(extras.allSatisfy { abs($0 - extras[0]) < 0.5 } && extras[0] > 1, "unequal air: \(extras)")
        #expect(abs(frames[3].maxX - 300) < 0.5, "the row does not span the glass: \(frames)")
    }

    /// The title unfolds with the pages: half way, the leaving and arriving
    /// segments are both half out, and the row still spans the glass.
    @Test func theTitleUnfoldsInStepWithThePages() {
        let bar = strip(width: 300)
        let rest = bar.debugSegmentNaturalWidths
        bar.setProgress(0.5)
        bar.layoutIfNeeded()
        let half = bar.debugSegmentNaturalWidths
        #expect(half[0] < rest[0] - 5 && half[1] > rest[1] + 5, "rest \(rest), half way \(half)")
        bar.setProgress(1)
        bar.layoutIfNeeded()
        let next = bar.debugSegmentNaturalWidths
        #expect(abs(next[0] - rest[1]) < 1, "Posts did not fold back to its glyph: \(next)")
        #expect(next[1] > rest[1] + 20, "Channels did not unfold: \(next)")
        #expect(abs((bar.debugSegmentFrames.last?.maxX ?? 0) - 300) < 0.5, "the spread lost the glass's end")
    }

    @Test func segmentsThatDontFitScrollAtTheirOwnWidths() {
        let many = Self.tabs + (1...8).map { SelectorTab(title: "Demo \($0)", symbol: .gallery) }
        let bar = strip(many, width: 300)
        #expect(bar.debugRowArrangement == "naturalsHug", "\(bar.debugRowArrangement)")
        #expect(bar.debugContentWidth > 300, "nothing to scroll: \(bar.debugContentWidth)")
    }

    @Test func voiceOverReadsEverySegmentsFullTitle() {
        let bar = strip(width: 300)
        let labels = (0..<4).map { index in
            bar.debugSegmentFrames.isEmpty ? nil : bar.accessibilityElementLabel(at: index)
        }
        #expect(labels == Self.tabs.map(\.title))
    }
}

private extension UIView {
    /// The `index`th segment's VoiceOver label, found in the view tree.
    func accessibilityElementLabel(at index: Int) -> String? {
        var buttons: [UIButton] = []
        func walk(_ view: UIView) {
            if let button = view as? UIButton, button.isAccessibilityElement { buttons.append(button) }
            view.subviews.forEach(walk)
        }
        walk(self)
        buttons.sort { $0.convert($0.bounds, to: self).minX < $1.convert($1.bounds, to: self).minX }
        return buttons.indices.contains(index) ? buttons[index].accessibilityLabel : nil
    }
}
