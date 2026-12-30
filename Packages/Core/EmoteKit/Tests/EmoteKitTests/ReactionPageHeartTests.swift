import DesignSystem
import Testing
import UIKit
@testable import EmoteKit

/// The rail's bubble and the page's ♥ (#3216): the ♥ is in the bubble while it is up
/// and back on the page after every kind of close, one cut short included; an opening
/// and a close turn into each other; the page's text under the rail, the library's
/// title. The bubble itself is iOS's (`ReactionPopover`), which only a device or the
/// simulator shows.
@MainActor
@Suite(.serialized, .sharesMainThread)
struct ReactionPageHeartTests {
    typealias Stage = ReactionOverlayStage

    // MARK: - The ♥

    enum Way: CaseIterable, Sendable { case outside, escape, dismissed, atOnce, pageLeft }

    /// Never two, never none: gone from the page while the bubble is up, back once
    /// it has gone, from the rail and from the library, told once.
    @Test(arguments: Way.allCases, [false, true])
    func itIsBackAfterEveryClose(_ way: Way, fromLibrary: Bool) async {
        let stage = Stage(.high)
        defer { stage.close() }
        var dismissed = 0
        stage.overlay.onDismiss = { dismissed += 1 }
        #expect(stage.glyphShown == 1)
        stage.open()
        if fromLibrary {
            stage.overlay.expand()
            stage.overlay.debugSettle()
        }
        #expect(stage.glyphShown == 0, "two ♥")
        switch way {
        case .outside: stage.overlay.debugTapOutside()
        case .escape: _ = stage.overlay.debugEscape()
        case .dismissed: stage.overlay.dismiss()
        case .atOnce: stage.overlay.dismiss(animated: false)
        case .pageLeft: stage.overlay.pageLeft()
        }
        if way == .atOnce || way == .pageLeft { #expect(stage.glyphShown == 1 && dismissed == 1, "not at once") }
        #expect(await settle { stage.glyphShown == 1 }, "the ♥ did not come back")
        #expect(await settle { stage.overlay.debugHost.superview == nil }, "the bubble stayed")
        #expect(dismissed == 1 && stage.caption.alpha == 1 && stage.surroundings == 1)
        #expect(await settle { stage.screen.view.subviews.allSatisfy { !($0 is UIToolbar) } }, "its double stayed")
        #expect(stage.row.subviews.elementsEqual([stage.heart]), "a picture of it stayed on the page")
    }

    /// The page's tints go grey while something is presented: the picture of the ♥
    /// keeps its colour, and the ♥ still follows its page after it.
    @Test func itsPictureKeepsItsColour() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        window.isHidden = false
        defer { window.isHidden = true }
        let page = UIView(frame: window.bounds)
        let glyph = UIImageView(frame: CGRect(x: 10, y: 10, width: 20, height: 20))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        glyph.image = UIGraphicsImageRenderer(size: glyph.bounds.size, format: format).image { $0.fill(glyph.bounds) }
            .withRenderingMode(.alwaysTemplate)
        glyph.tintColor = .red
        page.addSubview(glyph)
        window.addSubview(page)
        page.tintAdjustmentMode = .dimmed
        var shown: CGFloat = 1
        let heart = ReactionRailOverlay.PageHeart(in: glyph, rect: { glyph.bounds }, show: { shown = $0 })
        let picture = try #require(heart.picture()?.cgImage)
        #expect(shown == 0, "it shows under the bubble")
        var pixel: [UInt8] = [0, 0, 0, 0]
        let context = try #require(CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(picture, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        #expect(pixel[0] > 200 && pixel[1] < 90, "grey: \(pixel)")
        #expect(glyph.tintAdjustmentMode == .dimmed)
        page.tintAdjustmentMode = .normal
        #expect(glyph.tintAdjustmentMode == .normal, "the ♥ stays grey once the page is back")
    }

    // MARK: - One turns into the other

    /// A tap outside before the opening has ended closes it there and then.
    @Test(arguments: Stage.Page.allCases) func aTapAsItOpensClosesIt(_ page: Stage.Page) async {
        let stage = Stage(page)
        defer { stage.close() }
        var dismissed = 0
        stage.overlay.onDismiss = { dismissed += 1 }
        stage.open(settled: false)
        stage.overlay.debugTapOutside()
        #expect(!stage.overlay.isPresented, "it waits for the opening's end")
        #expect(await settle { dismissed == 1 && stage.glyphShown == 1 })
        #expect(stage.caption.alpha == 1 && stage.surroundings == 1)
    }

    /// Opened again before the bubble is home, the page is whole for the new one and
    /// its host is not told of a close: that would take the new post's rail down.
    @Test func openedAgainOnItsWayHomeItGoesOn() async throws {
        let stage = Stage()
        defer { stage.close() }
        var dismissed = 0
        stage.overlay.onDismiss = { dismissed += 1 }
        stage.open()
        let first = try #require(stage.overlay.bubble as? ReactionPlainBubble)
        stage.overlay.dismiss()
        stage.open()
        #expect(stage.overlay.isPresented && dismissed == 0, "the host lost the rail it just opened")
        #expect(stage.caption.alpha == 0 && stage.glyphShown == 0)
        // The first one done with, as UIKit says a second later.
        first.letGo()
        #expect(stage.overlay.isPresented && stage.overlay.debugHost.window != nil, "it took the new one's rail")
        #expect(stage.glyphShown == 0, "two ♥")
        stage.overlay.dismiss(animated: false)
        #expect(stage.caption.alpha == 1 && dismissed == 1 && stage.glyphShown == 1)
    }

    /// Closed from the library, the next opening is the rail's, ready to grow.
    @Test func afterTheLibraryItOpensOnTheRail() async {
        let stage = Stage()
        defer { stage.close() }
        stage.open()
        stage.overlay.expand()
        stage.overlay.debugSettle()
        stage.overlay.debugTapOutside()
        stage.overlay.debugSettle()
        stage.open()
        #expect(stage.overlay.grown == 0 && !stage.overlay.isExpanded && stage.overlay.debugArrowApex == 1)
        #expect(stage.overlay.canDrag(down: false), "it takes no swipe")
    }

    // MARK: - The page's text, the title

    /// The band of text right under the rail fades with it, the lines over it
    /// stay.
    @Test(arguments: Stage.Page.allCases) func theTextUnderTheRailFadesAndNoMore(_ page: Stage.Page) throws {
        let stage = Stage(page)
        defer { stage.close() }
        stage.open()
        let rail = stage.text.convert(stage.railFrame, from: nil)
        #expect(try shown(stage.text, at: CGPoint(x: 2, y: rail.minY + 3)) == 0, "a letter at the rail's round end")
        #expect(try shown(stage.text, at: CGPoint(x: 200, y: rail.midY)) == 0)
        #expect(try shown(stage.text, at: CGPoint(x: 2, y: rail.minY - 3)) == 1, "the line over the rail faded")
        stage.overlay.dismiss(animated: false)
        #expect(stage.text.layer.mask == nil, "the text did not come back")
    }

    /// How much of `view` its mask shows at `point`.
    private func shown(_ view: UIView, at point: CGPoint) throws -> CGFloat {
        guard let mask = view.layer.mask else { return 1 }
        var pixel: [UInt8] = [0, 0, 0, 0]
        let context = try #require(CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.translateBy(x: -point.x, y: -point.y)
        mask.render(in: context)
        return CGFloat(pixel[3]) / 255
    }

    /// The first section's title shows only with its whole line in the card.
    @Test(arguments: Stage.Page.allCases) func theTitleIsNeverCutByTheCardsTop(_ page: Stage.Page) throws {
        let stage = Stage(page)
        defer { stage.close() }
        stage.open()
        let overlay = stage.overlay
        let travel = try #require(overlay.growth?.travel)
        var seen = 0
        for step in 1...40 {
            overlay.debugDrag(by: travel * CGFloat(step) / 40 * page.opening)
            let picker = try #require(overlay.debugPanel)
            let header = try #require(picker.collectionView.supplementaryView(
                forElementKind: UICollectionView.elementKindSectionHeader, at: IndexPath(item: 0, section: 0)
            ) as? EmoteSectionHeader)
            guard header.alpha > 0 else { continue }
            seen += 1
            let title = header.label.convert(header.label.bounds, to: nil)
            #expect(title.minY >= (overlay.debugPanelCurrentFrame?.minY ?? 0) - 0.5, "cut at step \(step)")
        }
        #expect(seen > 3, "it never shows, or at once")
    }
}
