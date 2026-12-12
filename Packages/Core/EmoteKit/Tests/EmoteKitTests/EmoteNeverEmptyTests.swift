import DesignSystem
import MediaCore
import MediaUI
import Testing
import UIKit
@testable import EmoteKit

/// AN EMOTE DRAWS SOMETHING FROM ITS FIRST LAYOUT (the owner's device,
/// 2026-12-12): a feed caption swiped in — "😂😂😂 I can't believe that
/// actually happened" — showed holes where its emotes go for a third of a
/// second, then the emotes. Never an empty square: the art, its poster frame,
/// or its skeleton.
@MainActor
@Suite(.serialized, .sharesMainThread)
struct EmoteNeverEmptyTests {
    private let font = UIFont.systemFont(ofSize: 17)

    private func emote(_ id: String) throws -> Emote {
        try #require(EmoteCatalog.shared.emote(id: id))
    }

    /// A page beside the one on screen: a label in a clipping pager, laid out
    /// at `x` 400, past the pager's 400 pt bounds — attached, unseen.
    private func pagedLabel(_ text: String, engine: EmoteEngine) -> (EmoteLabel, UIScrollView, UIWindow) {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 400))
        window.isHidden = false
        let pager = UIScrollView(frame: window.bounds)
        pager.contentSize = CGSize(width: 800, height: 400)
        window.addSubview(pager)
        let label = EmoteLabel()
        label.engine = engine
        label.font = font
        label.textColor = .white
        label.numberOfLines = 0
        label.setEmoteText(text)
        pager.addSubview(label)
        label.frame = CGRect(x: 410, y: 10, width: 320, height: 30)
        label.layoutIfNeeded()
        return (label, pager, window)
    }

    /// The feed warmed the caption's art (`EmotePrefetch`): unseen, each
    /// square holds the art's poster frame; swiped in, it is there in the
    /// first frame, before any re-check; seen, the players take over.
    @Test func anUnseenLabelHoldsItsArtsPosterFrameUntilItIsSeen() throws {
        let engine = EmoteEngine(diskCache: nil, animationProvider: { _ in nil })
        let laugh = try emote("noto:1f602")
        for side in EmoteEngine.pixelBuckets {
            engine.insert(EmoteLabelTests.syntheticArt(side: side), for: laugh, pixelSide: side, motion: .loop)
        }
        let (label, pager, window) = pagedLabel("😂😂😂 I can't believe that actually happened", engine: engine)
        defer { window.isHidden = true }
        #expect(label.placedEmoteCount == 0, "an unseen label holds players")
        #expect(label.standInCount == 3 && label.standInArtCount == 3, "an unseen label's squares are empty")
        let stills = label.subviews.compactMap { $0 as? AnimatedIconView }
        #expect(stills.count == 3 && stills.allSatisfy { !$0.isHidden && $0.isPaused }, "a still plays")
        #expect(engine.isBaking(laugh, pixelSide: label.emotePixelSide, motion: .loop) == false)

        // Swiped in: no layout, no tick yet — the stills are what is seen.
        pager.contentOffset = CGPoint(x: 400, y: 0)
        #expect(label.standInCount == 3)

        EmoteVisibilityMonitor.shared.tick()
        label.layoutIfNeeded()
        #expect(label.showingEmoteCount == 3)
        #expect(label.standInCount == 0, "a still stayed under the art")
        #expect(label.coveredMarkIndices == [0, 1, 2], "a glyph behind an animated emote")
    }

    /// Art not in memory: a still skeleton holds each square, and nothing is
    /// asked for a label nobody sees.
    @Test func anUnseenLabelWithoutItsArtHoldsStillSkeletonsAndAsksNothing() throws {
        let gate = ArtGate()
        defer { gate.open() }
        let engine = EmoteEngine(diskCache: nil, animationProvider: { _ in nil })
        engine.artProvider = { _, side, _ in
            await gate.wait()
            return EmoteLabelTests.syntheticArt(side: side)
        }
        let fire = try emote("noto:1f525")
        let (label, _, window) = pagedLabel("so 🔥 good", engine: engine)
        defer { window.isHidden = true }
        #expect(label.standInCount == 1 && label.standInArtCount == 0)
        let bone = try #require(label.subviews.compactMap { $0 as? SkeletonBoneView }.first)
        #expect(!bone.isSweeping, "an unseen skeleton sweeps")
        #expect(label.pendingEmoteCount == 0, "an unseen label asked for its art")
        #expect(!engine.isBaking(fire, pixelSide: label.emotePixelSide, motion: .loop))
    }

    /// Art a read away (a bundled seed): its skeleton holds the square from
    /// the first layout, and the art takes it straight, with no arrival.
    @Test func aReadsSkeletonHoldsTheSquareFromTheFirstLayoutAndTheArtTakesItStraight() async throws {
        let gate = ArtGate()
        defer { gate.open() }
        let engine = EmoteEngine(diskCache: nil, seeds: .bundled, animationProvider: { _ in nil })
        engine.artProvider = { _, side, _ in
            await gate.wait()
            return EmoteLabelTests.syntheticArt(side: side)
        }
        engine.localArtGrace = 600
        let laugh = try emote("noto:1f602")
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 400))
        window.isHidden = false
        defer { window.isHidden = true }
        let label = EmoteLabel()
        label.engine = engine
        label.font = font
        label.setEmoteText("so 😂 good")
        window.addSubview(label)
        label.frame = CGRect(x: 10, y: 10, width: 320, height: 30)
        label.layoutIfNeeded()
        try #require(engine.isLocal(laugh, pixelSide: label.emotePixelSide, motion: .loop), "not a read")

        #expect(label.skeletonCount == 1, "a read's square is empty in its first frame")
        gate.open()
        let landed = await settle {
            label.layoutIfNeeded()
            return label.showingEmoteCount == 1
        }
        try #require(landed, "the read never landed")
        #expect(label.skeletonCount == 0)
        #expect(label.placeSkeletons.allSatisfy { $0.revealCount == 0 }, "a read bounced in")
    }
}
