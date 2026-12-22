import Foundation
@testable import MediaCore
@testable import MediaUI
import Testing
import UIKit
@testable import EmoteKit

/// The lifted preview (#3086), the owner's Telegram turned round: the post's
/// picture lifts into a preview centred on the screen, fitted between the
/// top safe area and the rail under it; it flies from exactly where the page
/// shows it and back onto it, on a spring taken from where it stands; the
/// full panel pushes it out of its way.
@MainActor
@Suite(.serialized, .sharesMainThread)
struct ReactionPreviewTests {
    private static let bounds = CGRect(x: 0, y: 0, width: 440, height: 956)

    /// The same rect, within a hair (a conversion through the window).
    private static func same(_ one: CGRect?, _ other: CGRect?) -> Bool {
        guard let one, let other else { return one == nil && other == nil }
        return abs(one.minX - other.minX) < 0.01 && abs(one.minY - other.minY) < 0.01
            && abs(one.width - other.width) < 0.01 && abs(one.height - other.height) < 0.01
    }
    /// A rail of counted emotes under its tail: 58 pt + 18.25 pt.
    private static let railSize = CGSize(width: 408, height: 58 + ReactionRailLayout.tailDepth)

    // MARK: - Where it stands

    /// A tall clip fills the room over the rail, the screen's width less its
    /// margins: its shape kept, centred, the rail right under it.
    @Test func aTallPictureFillsTheRoomOverTheRail() throws {
        let rest = ReactionPreviewLayout.rest(
            picture: CGSize(width: 1080, height: 1920), railSize: Self.railSize, in: Self.bounds,
            safeTop: 62, safeBottom: 34
        )
        let preview = try #require(rest.preview)
        #expect(abs(preview.width / preview.height - 1080.0 / 1920) < 0.001, "the picture's shape was not kept")
        #expect(abs(preview.midX - Self.bounds.midX) < 0.001, "not centred")
        #expect(preview.minY >= 62 + ReactionPreviewLayout.topMargin - 0.001, "under the top safe area")
        let gap = rest.rail.minY - preview.maxY
        #expect(abs(gap - ReactionPreviewLayout.railGap) < 0.001, "the rail is not under it")
        #expect(rest.rail.maxY <= 956 - 34 - ReactionPreviewLayout.bottomMargin + 0.001)
        #expect(rest.rail.minX == 16 && rest.rail.width == 408, "the rail is not the screen's width")
        // Fitted: as wide as the margins allow, or as tall as the room.
        let room = ReactionPreviewLayout.room(in: Self.bounds, safeTop: 62, safeBottom: 34)
        let tallest = room.height - ReactionPreviewLayout.railGap - Self.railSize.height
        #expect(abs(preview.width - 408) < 0.001 || abs(preview.height - tallest) < 0.001, "not aspect-fit")
    }

    /// A wide picture stands mid-screen with the rail right under it: the
    /// two are centred together in the room.
    @Test func aWidePictureAndItsRailAreCentredTogether() throws {
        let rest = ReactionPreviewLayout.rest(
            picture: CGSize(width: 1920, height: 1080), railSize: Self.railSize, in: Self.bounds,
            safeTop: 62, safeBottom: 34
        )
        let preview = try #require(rest.preview)
        #expect(preview.width == 408 && abs(preview.height - 408 * 1080 / 1920) < 0.001)
        let room = ReactionPreviewLayout.room(in: Self.bounds, safeTop: 62, safeBottom: 34)
        let group = CGRect(x: 0, y: preview.minY, width: 440, height: rest.rail.maxY - preview.minY)
        #expect(abs(group.midY - room.midY) < 0.001, "the preview and its rail are not centred")
    }

    /// A card of text never grows past the size the page shows it; with
    /// nothing to lift, the rail stands mid-room.
    @Test func aCardKeepsItsSizeAndNoPictureCentresTheRail() throws {
        let card = CGSize(width: 408, height: 180)
        let rest = ReactionPreviewLayout.rest(
            picture: card, largest: card, railSize: Self.railSize, in: Self.bounds, safeTop: 62, safeBottom: 34
        )
        #expect(try #require(rest.preview).size == card)
        let small = CGSize(width: 200, height: 90)
        let kept = ReactionPreviewLayout.rest(
            picture: small, largest: small, railSize: Self.railSize, in: Self.bounds, safeTop: 62, safeBottom: 34
        )
        #expect(try #require(kept.preview).size == small, "the card was scaled up")
        let none = ReactionPreviewLayout.rest(
            picture: nil, railSize: Self.railSize, in: Self.bounds, safeTop: 62, safeBottom: 34
        )
        let room = ReactionPreviewLayout.room(in: Self.bounds, safeTop: 62, safeBottom: 34)
        #expect(none.preview == nil && abs(none.rail.midY - room.midY) < 0.001)
    }

    /// The panel up: a preview clear of the card stays put; one in its way
    /// shrinks onto it, its shape and its centre line kept, under the top
    /// safe area.
    @Test func thePanelPushesThePreviewOutOfItsWay() {
        let rest = CGRect(x: 16, y: 70, width: 408, height: 725)
        let clear = ReactionPreviewLayout.abovePanel(
            rest: CGRect(x: 16, y: 300, width: 408, height: 230),
            card: CGRect(x: 16, y: 560, width: 408, height: 300), in: Self.bounds, safeTop: 62
        )
        #expect(clear == CGRect(x: 16, y: 300, width: 408, height: 230), "a preview clear of the card moved")
        let card = CGRect(x: 16, y: 570, width: 408, height: 336)
        let pushed = ReactionPreviewLayout.abovePanel(rest: rest, card: card, in: Self.bounds, safeTop: 62)
        #expect(abs(pushed.maxY - (card.minY - ReactionPreviewLayout.panelGap)) < 0.001, "not standing on the card")
        #expect(abs(pushed.minY - (62 + ReactionPreviewLayout.topMargin)) < 0.001)
        #expect(abs(pushed.width / pushed.height - rest.width / rest.height) < 0.001, "its shape changed")
        #expect(abs(pushed.midX - rest.midX) < 0.001)
    }

    /// The tail stands near the preview's leading edge, as Telegram's at its
    /// message's, on the capsule's straight edge.
    @Test func theTailPointsAtThePreviewsLeadingEdge() {
        let rail = CGRect(x: 16, y: 800, width: 408, height: Self.railSize.height)
        let wide = ReactionPreviewLayout.tailX(under: CGRect(x: 120, y: 100, width: 200, height: 300), rail: rail,
                                               capsuleHeight: 58)
        #expect(wide == 120 + ReactionPreviewLayout.tailInset - 16)
        let flush = ReactionPreviewLayout.tailX(under: CGRect(x: 16, y: 100, width: 408, height: 300), rail: rail,
                                                capsuleHeight: 58)
        #expect(flush == 29, "the tail left the straight edge")
        #expect(ReactionPreviewLayout.tailX(under: nil, rail: rail, capsuleHeight: 58) == 204)
    }

    // MARK: - The flight

    /// A 9:16 clip filling a 440 × 956 page: seen through the whole page,
    /// running past it on both sides.
    private static func tallClip() -> ReactionPreviewContent {
        let height: CGFloat = 956
        let width = height * 1080 / 1920
        return ReactionPreviewContent(
            view: UIView(), visibleFrame: bounds,
            pictureFrame: CGRect(x: (440 - width) / 2, y: 0, width: width, height: height),
            restCornerRadius: 14
        )
    }

    private static func emotes(_ count: Int) -> [ReactionRailItem] {
        EmoteCatalog.shared.all.filter(\.isUnicodeEmoji).prefix(count).enumerated().map { index, emote in
            ReactionRailItem(emote: emote, count: 100 - index)
        }
    }

    private func presenting(
        _ content: ReactionPreviewContent?, reducesMotion: Bool = false,
        _ body: (ReactionRailOverlay, UIWindow) async throws -> Void
    ) async rethrows {
        let window = UIWindow(frame: Self.bounds)
        window.isHidden = false
        let source = UIView(frame: CGRect(x: 245, y: 760, width: 44, height: 44))
        window.addSubview(source)
        let overlay = ReactionRailOverlay(engine: EmoteEngine(diskCache: nil))
        overlay.reducesMotion = { reducesMotion }
        defer {
            overlay.dismiss(animated: false)
            window.subviews.forEach { $0.removeFromSuperview() }
            window.isHidden = true
        }
        overlay.present(Self.emotes(12), from: .init(view: source, preview: content), in: window)
        try await body(overlay, window)
    }

    /// The copy starts pixel for pixel over the page's picture — the window
    /// it is seen through, the whole picture, the page's square corner — and
    /// flies to its rest over the rail, the media cards' corner; the close
    /// flies it back onto the page exactly, then gives it back.
    @Test func theCopyFliesFromThePagesPictureAndBackOntoIt() async throws {
        let content = Self.tallClip()
        var dismissed = 0
        try await presenting(content) { overlay, window in
            overlay.onDismiss = { dismissed += 1 }
            #expect(overlay.debugPreviewCopy === content.view, "the host's copy is not what lifts")
            let poses = overlay.debugPreviewPoses
            let rest = try #require(overlay.debugPreviewRest)
            try #require(poses.count == 2, "\(poses.count) poses")
            #expect(Self.same(poses[0].visible, content.visibleFrame))
            #expect(Self.same(poses[0].whole, content.pictureFrame))
            #expect(poses[0].corner == 0, "the lift did not start on the page's corner")
            #expect(Self.same(poses[1].visible, rest) && Self.same(poses[1].whole, rest) && poses[1].corner == 14)
            #expect(rest.maxY < overlay.rail.frame.minY, "the preview is not over the rail")
            #expect(abs(rest.midX - window.bounds.midX) < 0.001)
            // The model at rest, the picture on its way.
            #expect(Self.same(overlay.debugPreviewFrame, rest))
            overlay.debugTapOutside()
            let home = try #require(overlay.debugPreviewPoses.last)
            #expect(Self.same(home.visible, content.visibleFrame) && Self.same(home.whole, content.pictureFrame),
                    "the close did not land on the page's picture")
            #expect(home.corner == 0, "the close did not land on the page's corner")
            #expect(await settle { dismissed == 1 }, "the flight home never ended")
            #expect(overlay.debugPreviewCopy == nil, "the copy was not given back")
        }
    }

    /// A close caught mid-lift turns round from where the copy stands, at
    /// the speed it had: at the turn the copy is where the lift had it — not
    /// at the lift's end (its model, ~70 pt lower here) nor back on the page
    /// — and a moment later it is still moving the lift's way, slowing,
    /// before it heads home. The overlay's clock is held still to read it.
    @Test func aCloseMidLiftTurnsRoundFromWhereTheCopyStandsAtItsSpeed() async throws {
        let window = UIWindow(frame: Self.bounds)
        window.isHidden = false
        let overlay = ReactionRailOverlay(engine: EmoteEngine(diskCache: nil))
        overlay.reducesMotion = { false }
        let clock = overlay.debugHost.layer
        clock.speed = 0
        clock.timeOffset = 0
        defer {
            clock.speed = 1
            overlay.dismiss(animated: false)
            window.subviews.forEach { $0.removeFromSuperview() }
            window.isHidden = true
        }
        let content = Self.tallClip()
        overlay.present(Self.emotes(12), from: .init(view: window, preview: content), in: window)
        CATransaction.flush()
        let preview = try #require(overlay.debugHost.subviews.first { $0 is ReactionPreviewView })
        let rest = try #require(overlay.debugPreviewRest)
        // The lift's start on the held clock.
        let lift = try #require(preview.layer.animationKeys()?.compactMap { preview.layer.animation(forKey: $0) }.first)
        let zero = lift.beginTime
        func standing(at time: CFTimeInterval) throws -> CGRect {
            clock.timeOffset = zero + time
            CATransaction.flush()
            return try #require(preview.layer.presentation()?.frame)
        }
        let start = try standing(at: 0)
        #expect(abs(start.minY - content.visibleFrame.minY) < 0.5, "the lift did not start on the page: \(start)")
        let before = try standing(at: 0.06)
        try #require(before.minY > start.minY + 5 && before.minY < rest.minY - 10, "guard: mid-lift, \(before)")
        overlay.dismiss()
        CATransaction.flush()
        let turn = try standing(at: 0.06)
        #expect(abs(turn.minY - before.minY) < 0.5 && abs(turn.height - before.height) < 0.5,
                "the copy jumped at the turn: \(before) → \(turn)")
        let carried = try standing(at: 0.066)
        #expect(carried.minY > turn.minY, "the copy lost its speed at the turn: \(turn) → \(carried)")
        let home = try standing(at: 2)
        #expect(abs(home.minY - content.visibleFrame.minY) < 0.5, "the copy did not go home: \(home)")
    }

    /// Reduce Motion: no flight; the preview fades in at its rest.
    @Test func reduceMotionFadesThePreviewInAtItsRest() async throws {
        try await presenting(Self.tallClip(), reducesMotion: true) { overlay, _ in
            let poses = overlay.debugPreviewPoses
            #expect(poses.count == 1 && Self.same(poses.first?.visible, overlay.debugPreviewRest), "it flew")
        }
    }

    /// The panel pushes the preview out of its way, on the card's spring:
    /// shrunk onto the card's top, its shape kept.
    @Test func thePanelMakesRoomForThePreview() async throws {
        let content = Self.tallClip()
        try await presenting(content) { overlay, window in
            overlay.showsExpandButton = true
            overlay.heights = EmoteKeyboardHeight(defaults: UserDefaults(suiteName: "preview-\(UUID())") ?? .standard)
            // Shown on this opening: the chevron comes with the next.
            overlay.dismiss(animated: false)
            overlay.present(Self.emotes(12), from: .init(view: window, preview: content), in: window)
            let rest = try #require(overlay.debugPreviewRest)
            overlay.expand()
            let card = try #require(overlay.debugPanelFrame)
            let pushed = try #require(overlay.debugPreviewPoses.last?.visible)
            #expect(pushed.maxY <= card.minY - ReactionPreviewLayout.panelGap + 0.001, "the preview is under the card")
            #expect(abs(pushed.width / pushed.height - rest.width / rest.height) < 0.001)
            #expect(pushed.height < rest.height, "it did not shrink")
        }
    }
}
