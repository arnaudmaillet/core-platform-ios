import Foundation
import Testing
import UIKit
@testable import EmoteKit

/// One reaction per emote per viewer (#3084, `-reaction-toggle`): on the
/// rail, a tap on an emote the viewer gave takes it back — one fewer, the
/// tint and the selected trait gone — and a tap on another gives it; off,
/// every tap is one more (`ReactionRailViewTests`).
@MainActor
@Suite(.serialized, .sharesMainThread)
struct ReactionRailToggleTests {
    private func warmEngine(_ emotes: [Emote]) -> EmoteEngine {
        let engine = EmoteEngine(diskCache: nil)
        let art = EmoteLabelTests.syntheticArt(side: EmoteTileView.pixelSide)
        for emote in emotes {
            engine.insert(art, for: emote, pixelSide: EmoteTileView.pixelSide, motion: .loop)
            engine.insert(art, for: emote, pixelSide: EmoteTileView.pixelSide, motion: .still)
        }
        return engine
    }

    private func emotes(_ count: Int) -> [Emote] {
        Array(EmoteCatalog.shared.all.filter(\.isUnicodeEmoji).prefix(count))
    }

    /// The viewer's emote taken back, another given; the like's too, until
    /// the host says what its like made of it.
    @Test func aToggledItemIsGivenOrTakenBack() throws {
        let emote = try #require(emotes(1).first)
        let mine = ReactionRailItem(emote: emote, count: 12, isMine: true)
        #expect(mine.toggled() == ReactionRailItem(emote: emote, count: 11, isMine: false))
        #expect(mine.toggled().toggled() == mine)
        let theirs = ReactionRailItem(emote: emote, count: nil)
        #expect(theirs.toggled() == ReactionRailItem(emote: emote, count: 1, isMine: true))
        let like = ReactionRailItem(emote: emote, count: 1, isMine: true, isLike: true)
        #expect(like.toggled() == ReactionRailItem(emote: emote, count: 0, isMine: false, isLike: true))
    }

    /// A tap on the viewer's emote takes it back: one fewer, no longer
    /// selected; a tap on another gives it.
    @Test func aTapOnTheViewersEmoteTakesItBack() {
        let emotes = self.emotes(3)
        let rail = ReactionRailView(engine: warmEngine(emotes))
        rail.configure(
            items: [
                ReactionRailItem(emote: emotes[0], count: 9),
                ReactionRailItem(emote: emotes[1], count: 4, isMine: true),
                ReactionRailItem(emote: emotes[2], count: nil),
            ],
            showsExpand: false, availableWidth: 408
        )

        let taken = rail.react(at: 1, reducesMotion: true, toggles: true)
        #expect(taken?.count == 3 && taken?.isMine == false)
        #expect(rail.debugCountText(1) == "3")
        #expect(!rail.slots[1].accessibilityTraits.contains(.selected), "the emote taken back still reads as the viewer's")

        let given = rail.react(at: 0, reducesMotion: true, toggles: true)
        #expect(given?.count == 10 && given?.isMine == true)
        #expect(rail.slots[0].accessibilityTraits.contains(.selected))
    }

    /// The overlay toggles when asked: the host is told the emote taken
    /// back, and the rail closes as after any reaction.
    @Test func theOverlayTellsTheHostTheEmoteTakenBack() async throws {
        let emotes = self.emotes(3)
        let overlay = ReactionRailOverlay(engine: warmEngine(emotes))
        overlay.reducesMotion = { true }
        overlay.togglesReactions = true
        var told: [ReactionRailItem] = []
        var dismissed = 0
        overlay.onSelect = { told.append($0) }
        overlay.onDismiss = { dismissed += 1 }
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 440, height: 956))
        let screen = UIViewController()
        ReactionRailOverlay.debugStandsInTheWindow = true
        window.rootViewController = screen
        window.isHidden = false
        screen.view.frame = window.bounds
        let source = UIView(frame: CGRect(x: 245, y: 760, width: 44, height: 44))
        screen.view.addSubview(source)
        defer {
            window.rootViewController = nil
            window.subviews.forEach { $0.removeFromSuperview() }
            window.isHidden = true
        }
        let items = [
            ReactionRailItem(emote: emotes[0], count: 9),
            ReactionRailItem(emote: emotes[1], count: 4, isMine: true),
        ]
        overlay.present(items, from: .init(view: source), in: window)

        overlay.rail.debugTap(1)

        #expect(told == [ReactionRailItem(emote: emotes[1], count: 3, isMine: false)])
        #expect(await settle { dismissed == 1 }, "taking a reaction back did not close the rail")
    }
}
