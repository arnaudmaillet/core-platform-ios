import CoreModels
import PostGrid
import PostSurfaces
import Testing
import Transitions
import TransitionsTestKit
import UIKit
@testable import Chat
@testable import MediaPlayback
@testable import ThreadKit

/// A conversation's shared posts through the hero's conformance kit (#3016),
/// on the REAL screen: the bubble the tap leaves from and the close lands on.
@MainActor
struct HeroConformanceChatTests {
    /// A video bubble: the close hands it the page's player, and the card
    /// stays until the bubble draws it (#2742).
    @Test func aPlayingBubble() async throws {
        try await withPlayingBubble { adopter in
            var gaps: Set<HeroKnownGap> = []
            for rule in HeroRule.allCases where rule != .nothingFadesAfterTheCard {
                let report = await HeroConformance.check(rule, of: adopter)
                #expect(report.violations.isEmpty, "\(report.violations)")
                gaps.formUnion(report.knownGaps)
            }
            #expect(gaps == [.stallOnTapBack])
        }
    }

    /// ⚠️ A KNOWN GAP, NOT THE CORE'S. The bubble's surface wears its cover as
    /// a poster (`MediaSurface.beginPreview`), and the poster starts its fade
    /// (1/30 s) as the first frame is drawn, in the moment `isDrawingVisibly`
    /// says the landing is ready. A card that leaves at once leaves over it.
    /// It takes that timing to see it, hence intermittent. Once the answer
    /// waits for the poster, this rule joins the others above.
    @Test func aPlayingBubblesPosterMayStillFade() async throws {
        try await withPlayingBubble(fades: true) { adopter in
            let report = await HeroConformance.check(.nothingFadesAfterTheCard, of: adopter)
            withKnownIssue("the poster's fade outlives the card", isIntermittent: true) {
                #expect(report.violations.isEmpty, "\(report.violations)")
            }
        }
    }

    /// The middle one of three video bubbles, on screen and playing.
    private func withPlayingBubble(
        fades: Bool = false, _ body: (HeroAdopterFixture) async throws -> Void
    ) async throws {
        let rig = ConversationBubbleAutoplayTests()
        let recorder = rig.heldReader(["post-v0", "post-v1", "post-v2"])
        let (screen, window) = rig.screen(ConversationBubbleAutoplayTests.threeVideos(), reader: recorder.reader())
        defer { window.isHidden = true }
        _ = try await rig.active(screen)
        let bubble = try await rig.centre(screen, "v1")
        let picture = try Self.colour(of: #require(bubble.renderedCover))

        try await body(HeroAdopterFixture(
            name: "bubble", picture: picture, makeSurface: Self.surface, landingWaits: true,
            // The picture alone: the play mark over it changes in its own time.
            landingView: { _ in bubble.loadedVideoRenderView }
        ) { stage in
            // Back on the conversation, as the last check's close left it.
            screen.beginAppearanceTransition(true, animated: false)
            screen.endAppearanceTransition()
            recorder.heroes = []
            bubble.debugTap()
            Self.playLanding(of: bubble, on: stage, fades: fades)
            guard let origin = recorder.heroes.first?.origin else { fatalError("the tap opened no hero") }
            return ExternalHeroZoomSource(origin: origin)
        })
    }

    /// A shared gallery's tile (#2820): a still out, the page's player home.
    @Test func aGalleryTile() async throws {
        let rig = ConversationSharedGalleryTests()
        let (screen, window) = rig.screen(
            [ConversationSharedGalleryTests.message(
                "g", post: ConversationSharedGalleryTests.carousel("post-g", pageCount: 12)
            )]
        )
        defer { window.isHidden = true }
        let bubble = try await rig.bubble(screen, "g")
        await rig.settle { bubble.coverImage(page: 2) != nil }
        let cover = try #require(bubble.coverImage(page: 2))
        let post = GalleryPost(
            id: PostID("post-g"), kind: .photo, isRepost: false, thumbnailURL: nil, aspectRatio: 0.8,
            caption: "", publishedAtMS: 0
        )

        let report = await HeroConformance.check(HeroAdopterFixture(
            name: "gallery tile", picture: try Self.colour(of: cover), makeSurface: Self.surface, landingWaits: false
        ) { _ in
            ExternalHeroZoomSource(origin: screen.heroOrigin(for: post, cover: cover, messageID: "g", page: 2))
        })
        #expect(report.violations.isEmpty, "\(report.violations)")
        #expect(report.knownGaps == [.stallOnTapBack])
    }

    // MARK: - Fixtures

    /// The bubble's own surface follows the stage, each time the hold asks: a
    /// frame on screen when the landing is shown, none before.
    ///
    /// ⚠️ NO CLOCK. A playing surface is ready while its last frame is under
    /// 83 ms old and its fade is over, and the hold gives up after 0.75 s. A
    /// loop feeding frames beside the test lost both races on a slow runner
    /// (PR 3211): the picture was there and the test had stopped sending it.
    /// So the frame comes with the question, never grows old, and is up whole,
    /// unless its fades are what the check is about.
    private static func playLanding(of bubble: ThreadSharedPostView, on stage: HeroStage, fades: Bool) {
        stage.onLandingAsked = { [weak bubble] isShown in
            guard let own = bubble?.loadedVideoRenderView else { return }
            own.drawnFirstFrameOverride = isShown
            guard isShown else { return }
            if fades { own.frameDidEnqueue() } else { UIView.performWithoutAnimation { own.frameDidEnqueue() } }
            own.lastFrameHostTime = .infinity
            // The answer reads what is presented, not what is set.
            CATransaction.flush()
        }
    }

    /// A surface handed a frame its layer has not drawn.
    private static func surface() -> HeroTestSurface {
        let view = VideoRenderView()
        view.paintsOpaqueGround = false
        view.drawnFirstFrameOverride = false
        view.frameDidEnqueue()
        return HeroTestSurface(view: view) { view.drawnFirstFrameOverride = $0 }
    }

    /// The flat colour of a placeholder cover.
    private static func colour(of image: UIImage) throws -> UIColor {
        var bytes: [UInt8] = [0, 0, 0, 0]
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(
            data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(try #require(image.cgImage), in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let drawn = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        return UIColor(
            red: CGFloat(drawn[0]) / 255, green: CGFloat(drawn[1]) / 255, blue: CGFloat(drawn[2]) / 255, alpha: 1
        )
    }
}
