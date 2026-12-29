import DesignSystem
import Testing
import UIKit
@testable import EmoteKit

/// The post's ♥ and its count under a library that opens down over their row,
/// and the library's way home (#3215): they go with the library's foot, both
/// ways, in their capsule, the page's own hidden meanwhile — one ♥ at every
/// frame, never two, never none.
@MainActor
@Suite(.serialized, .sharesMainThread)
struct ReactionCarriedTests {
    typealias Stage = ReactionOverlayStage

    // MARK: - Under the foot

    /// The carried ♥'s centre, in the window.
    private func symbol(of carried: ReactionCarriedView) throws -> CGPoint {
        let image = try #require(carried.control?.imageView)
        return image.convert(CGPoint(x: image.bounds.midX, y: image.bounds.midY), to: nil)
    }

    /// Under a finger, both ways: 8 pt under the foot, on the card's trailing
    /// edge at the end, its ♥ on the page's at home.
    @Test func itGoesWithTheLibrarysFootBothWays() throws {
        let stage = Stage(.high)
        defer { stage.close() }
        stage.open()
        let overlay = stage.overlay
        let carried = overlay.carried
        let travel = try #require(overlay.growth?.travel)
        let heart = stage.heart.convert(CGPoint(x: 22, y: 20), to: nil)
        for step in Array(1...10) + Array((1...9).reversed()) {
            overlay.debugDrag(by: travel * CGFloat(step) / 10)
            let gap = try carried.frame.minY - #require(overlay.debugPanelCurrentFrame).maxY
            #expect(abs(gap - RailPlacement.gap) <= 1.001, "step \(step): \(gap) pt under the foot")
            #expect(!carried.isHidden && carried.alpha == 1)
            #expect(stage.glyphShown == 0, "two ♥")
            #expect((carried.debugContainer == 1) == (step >= 3), "step \(step): container \(carried.debugContainer)")
        }
        overlay.debugDrag(by: travel)
        #expect(abs(carried.frame.maxX - (overlay.debugPanelFrame?.maxX ?? 0)) < 0.01, "off the card's edge")
        overlay.debugDrag(by: 0.5)
        let home = try symbol(of: carried)
        #expect(abs(home.x - heart.x) < 0.6 && abs(home.y - heart.y) < 1, "it jumps out of its row: \(home)")
        #expect(carried.debugContainer < 0.01)
        overlay.debugDrag(by: 0)
        #expect(carried.isHidden && stage.glyphShown == 1, "no ♥ in the row")
    }

    /// The library over the row leaves the ♥ where it is.
    @Test func aLibraryOpeningUpLeavesItInItsRow() {
        let stage = Stage(.low)
        defer { stage.close() }
        stage.open()
        stage.overlay.expand()
        stage.overlay.debugSettle()
        #expect(stage.overlay.carried.isHidden && stage.glyphShown == 1)
    }

    /// Reduce Motion: out at one place, in at the other, no travel; closed, it
    /// fades with the library and nothing folds.
    @Test func reduceMotionFadesItFromOnePlaceToTheOther() throws {
        let stage = Stage(.high, reducesMotion: true)
        defer { stage.close() }
        stage.open()
        let overlay = stage.overlay
        let end = try #require(overlay.debugPlacement?.carried?.end)
        let travel = try #require(overlay.growth?.travel)
        for share: CGFloat in [0.2, 0.5, 0.8] {
            overlay.debugDrag(by: travel * share)
            #expect(overlay.carried.isHidden || overlay.carried.frame == end, "it travelled")
            #expect(stage.glyphShown == 0 || overlay.carried.alpha == 0, "\(share): two ♥")
        }
        #expect(overlay.carried.alpha > 0.5)
        overlay.debugEndDrag()
        overlay.debugSettle()
        var now = CACurrentMediaTime()
        overlay.debugHoldClock { now }
        overlay.debugTapOutside()
        now += 0.04
        overlay.debugTick()
        #expect(overlay.debugPanelCurrentFrame == overlay.debugPanelFrame && overlay.panelShare.value == 1, "it folds")
        #expect(overlay.debugPresence < 1)
    }

    /// It shows what the viewer gave: the like first, else their emote, else
    /// the ♥; the emote comes in with the container, from the page's ♥.
    @Test func itShowsTheViewersReaction() throws {
        let stage = Stage(.high)
        defer { stage.close() }
        var items = Stage.reactions(6)
        items[1] = ReactionRailItem(emote: items[1].emote, count: 3, isMine: false)
        let carried = stage.overlay.carried
        func open(_ items: [ReactionRailItem]) {
            stage.overlay.dismiss(animated: false)
            stage.open(items)
            stage.overlay.expand()
            stage.overlay.debugSettle()
        }
        open(items)
        #expect(carried.content == nil && carried.control?.glyphOpacity == 1)
        items[1] = ReactionRailItem(emote: items[1].emote, count: 3, isMine: true)
        open(items)
        let tile = try #require(carried.content as? EmoteTileView)
        #expect(tile.alpha == 1 && carried.control?.glyphOpacity == 0)
        let place = tile.convert(CGPoint(x: tile.bounds.midX, y: tile.bounds.midY), to: nil)
        let heart = try symbol(of: carried)
        #expect(abs(place.x - heart.x) < 0.5 && abs(place.y - heart.y) < 0.5, "not in the ♥'s place")
        let count = try #require(carried.control?.titleLabel)
        #expect(tile.frame.maxX <= count.convert(count.bounds, to: carried).minX + 0.5, "on its count")
        carried.pose(0)
        #expect(tile.alpha == 0 && carried.control?.glyphOpacity == 1, "home is not the page's ♥")
        open([ReactionRailItem(emote: items[0].emote, count: 9, isMine: true, isLike: true)] + items.dropFirst())
        #expect(carried.content == nil, "the like does not come first")
    }

    /// The count is the page's own button's, as it changes: the capsule grows
    /// toward the leading side, its trailing edge on the card's, and stays
    /// inside the card on a narrow one; the page gets its row back.
    @Test func itsCountFollowsThePagesAndKeepsTheCardsEdge() throws {
        let stage = Stage(.high)
        defer { stage.close() }
        stage.likes.count = nil
        stage.open()
        stage.overlay.expand()
        stage.overlay.debugSettle()
        let carried = stage.overlay.carried, twin = try #require(stage.twin)
        #expect(carried.control === twin && twin.superview === carried)
        #expect(twin.accessibilityValue == nil && twin.isAccessibilityElement && !carried.isAccessibilityElement)
        let edge = try #require(stage.overlay.debugPanelFrame).maxX
        var widths: [CGFloat] = []
        for count in [nil, 9, 493, 494, 24_500, 999_000] {
            twin.setContent(.init(symbol: "heart", count: count), animated: false)
            carried.layoutIfNeeded()
            widths.append(carried.frame.width)
            #expect(abs(carried.frame.maxX - edge) < 0.01 && carried.frame.height == ReactionCarriedView.height)
            #expect(carried.frame.width >= twin.frame.width, "\(count ?? 0) spills over")
            #expect(twin.accessibilityValue == count.map(String.init))
        }
        #expect(widths[2] == widths[3], "it jitters from one count to the next")
        #expect(widths[0] < widths[2] && widths[2] < widths[5], "it does not grow: \(widths)")
        #expect(carried.frame.minX > 320 / 2, "past the card on the narrowest screen")
        stage.overlay.dismiss(animated: false)
        #expect(twin.superview == nil && stage.glyphShown == 1)
    }

    // MARK: - The page's text, the title

    /// The band of text right under the rail fades with it, the lines over it
    /// stay, and the platter lets nothing through.
    @Test(arguments: Stage.Page.allCases) func theTextUnderTheRailFadesAndNoMore(_ page: Stage.Page) throws {
        let stage = Stage(page)
        defer { stage.close() }
        stage.open()
        let rail = stage.text.convert(stage.overlay.rail.frame, from: nil)
        #expect(try shown(stage.text, at: CGPoint(x: 2, y: rail.minY + 3)) == 0, "a letter at the rail's round end")
        #expect(try shown(stage.text, at: CGPoint(x: 200, y: rail.midY)) == 0)
        #expect(try shown(stage.text, at: CGPoint(x: 2, y: rail.minY - 3)) == 1, "the line over the rail faded")
        for style in [UIUserInterfaceStyle.light, .dark] {
            let fill = ReactionRailView.platterFill.resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
            #expect(fill.cgColor.alpha == 1, "the text reads through")
        }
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

    // MARK: - The way home

    /// How the library is closed, and how far grown it stood.
    enum Way: CaseIterable, Sendable { case outside, escape, reaction }
    struct Close: Sendable {
        let way: Way
        let grown: CGFloat
        static let all = Way.allCases.flatMap { way in [CGFloat(1), 0.5].map { Close(way: way, grown: $0) } }
    }

    /// Every way of closing folds the library back the way it opened, from
    /// wherever it stands: one edge still, the other coming back to the rail,
    /// the ♥ with it; the rail leaves in the same movement, whole until the
    /// library is nearly the rail again, and everything ends together.
    @Test(arguments: Stage.Page.allCases, Close.all)
    func closedFromTheLibraryItFoldsBackInOneMovement(_ page: Stage.Page, _ closed: Close) async throws {
        let stage = Stage(page)
        defer { stage.close() }
        stage.open()
        let overlay = stage.overlay
        let travel = try #require(overlay.growth?.travel)
        overlay.debugDrag(by: travel * closed.grown * page.opening)
        overlay.drag = nil
        var now: CFTimeInterval = 100
        overlay.debugHoldClock { now }
        switch closed.way {
        case .outside: overlay.debugTapOutside()
        case .escape: _ = overlay.debugEscape()
        case .reaction:
            overlay.debugPick(at: IndexPath(item: 2, section: 0))
            #expect(await settle { !overlay.isPresented }, "the reaction did not close")
        }
        let placed = try #require(overlay.debugPlacement)
        var shares: [(panel: CGFloat, presence: CGFloat)] = [(overlay.panelShare.value, overlay.debugPresence)]
        for _ in 0..<40 where overlay.debugHost.superview != nil {
            now += 1 / 120
            overlay.debugTick()
            guard overlay.debugHost.superview != nil else { break }
            let card = try #require(overlay.debugPanelCurrentFrame)
            shares.append((overlay.panelShare.value, overlay.debugPresence))
            let still = page == .low ? card.maxY - placed.rail.maxY : card.minY - placed.rail.minY
            #expect(abs(still) < 0.01, "the still edge moved")
            #expect(overlay.card?.debugKeepsThePanelIn == true, "the library shows outside its card")
            guard page == .high, overlay.panelShare.value > 0 else { continue }
            #expect(abs(overlay.carried.frame.minY - card.maxY - RailPlacement.gap) <= 1.001, "the ♥ left the foot")
            #expect(!overlay.carried.isHidden && stage.glyphShown == 0, "two ♥, or none")
        }
        #expect(overlay.debugHost.superview == nil && stage.glyphShown == 1, "the close never ended")
        #expect(abs(now - 100 - ReactionPace.close) < 0.1, "not the close's pace: \(now - 100)")
        #expect(zip(shares, shares.dropFirst()).allSatisfy { $0.panel > $1.panel }, "it stops on the way")
        let late = 0.25 * closed.grown + 0.001
        #expect(shares.allSatisfy { $0.panel <= late || $0.presence == 1 }, "it fades before it folds")
        #expect(shares.contains { $0.panel > 0 && $0.presence < 1 }, "a fold, then a fade")
        #expect(try #require(shares.last).panel < 0.03, "the ♥ jumps at the landing")
    }

    /// A drag catches it mid-fold without a jump, either way; at its very end,
    /// the rail leaving, it goes on.
    @Test(arguments: Stage.Page.allCases) func aDragCatchesTheFold(_ page: Stage.Page) throws {
        let stage = Stage(page)
        defer { stage.close() }
        var now: CFTimeInterval = 100
        stage.open()
        let overlay = stage.overlay
        overlay.expand()
        overlay.debugSettle()
        overlay.debugHoldClock { now }
        overlay.debugTapOutside()
        now += 0.03
        overlay.debugTick()
        let caught = overlay.panelShare.value
        #expect(caught > 0.3 && caught < 1 && overlay.debugPresence == 1, "guard: mid-fold, \(caught)")
        overlay.debugDrag(by: 0.01 * page.opening)
        #expect(overlay.isPresented && abs(overlay.panelShare.value - caught) < 0.001, "it jumped, or was not caught")
        overlay.debugDrag(by: 400 * page.opening)
        overlay.debugEndDrag()
        overlay.debugSettle()
        #expect(overlay.isExpanded && overlay.panelShare.value == 1 && overlay.debugHost.superview != nil)
        overlay.debugTapOutside()
        now += 0.1
        overlay.debugTick()
        #expect(overlay.debugPresence < 1 && overlay.debugPresence > 0, "guard: the rail is leaving")
        #expect(!overlay.canDrag(down: true) && !overlay.canDrag(down: false))
    }
}
