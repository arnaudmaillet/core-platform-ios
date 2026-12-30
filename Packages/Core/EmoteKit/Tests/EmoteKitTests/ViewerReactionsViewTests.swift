import Testing
import UIKit
@testable import EmoteKit

/// The viewer's reactions in a post's ♥ (#3216): which stand in for it, in what
/// order they lie, how they are cut, still, and what a change keeps.
@MainActor
@Suite(.serialized, .sharesMainThread)
struct ViewerReactionsViewTests {
    private let laugh = "noto:1f606"
    private let fire = "noto:1f525"
    private let clap = "noto:1f44f"

    private func hosting(_ body: @MainActor (ViewerReactionsView, UIWindow) async throws -> Void) async rethrows {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        window.isHidden = false
        let view = ViewerReactionsView(layout: .mediaPage, engine: ReactionOverlayStage.engine)
        view.reducesMotion = { false }
        view.center = CGPoint(x: 100, y: 100)
        window.addSubview(view)
        defer {
            view.removeFromSuperview()
            window.isHidden = true
        }
        try await body(view, window)
    }

    /// Nothing, and ❤️ once, are the button's own ♥; anything else stands in.
    @Test func onlyEmotesStandInForTheHeart() {
        #expect(!ViewerReactionsView.standsIn(for: .none) && !ViewerReactionsView.standsIn(for: .heart))
        #expect(ViewerReactionsView.standsIn(for: ViewerReactions([laugh])))
        #expect(ViewerReactionsView.standsIn(for: ViewerReactions([ViewerReactions.heartID, ViewerReactions.heartID])))
        #expect(ViewerReactionsView.standsIn(for: ViewerReactions([ViewerReactions.heartID, laugh])))
    }

    /// Shown as it stands, an emote is still from the first frame, its art or
    /// a skeleton in its square; given now, it plays once then rests.
    @Test func theyStandStillAndOneJustGivenPlaysOnce() async throws {
        await hosting { view, _ in
            view.show(ViewerReactions([laugh]), animated: false)
            #expect(view.debugTiles.allSatisfy { !$0.isPlaying && !$0.isAnimating && $0.isShowingArt })
            view.show(ViewerReactions([laugh, fire]), animated: true)
            #expect(view.debugTiles.allSatisfy { !$0.isPlaying }, "it was left to loop")
            #expect(await settle { view.debugTiles.allSatisfy { !$0.isAnimating } }, "it never comes to rest")
        }
        let cold = ViewerReactionsView(layout: .card, engine: EmoteEngine(diskCache: nil))
        cold.show(ViewerReactions([laugh]), animated: false)
        #expect(cold.debugTiles.allSatisfy { $0.isShowingArt || $0.showsSkeleton }, "an empty square")
    }

    /// Reduce Motion: nothing plays, nothing travels.
    @Test func reduceMotionShowsTheStillAtOnce() async throws {
        await hosting { view, _ in
            view.reducesMotion = { true }
            view.show(ViewerReactions([laugh, fire]), animated: true)
            #expect(view.debugTiles.allSatisfy { !$0.isAnimating && $0.transform == .identity })
        }
    }

    /// The oldest replaced: the two that stay are the same tiles, moved.
    @Test func whatStaysIsNotDrawnAgain() async throws {
        await hosting { view, _ in
            view.show(ViewerReactions([laugh, fire, clap]), animated: false)
            let before = view.debugTiles
            view.show(ViewerReactions([fire, clap, ViewerReactions.heartID]), animated: true)
            #expect(view.debugTiles.prefix(2).elementsEqual(before.suffix(2), by: ===))
            #expect(await settle { before[0].superview == nil }, "the oldest stays drawn")
        }
    }

    /// In a line round one centre, the first given at the back, each but the last
    /// cut; one alone is whole, at the heart's size.
    @Test func aLineIsCutBehindEachFront() async throws {
        await hosting { view, _ in
            view.show(ViewerReactions([laugh]), animated: false)
            #expect(view.debugTiles[0].layer.mask == nil && view.bounds.width == 26)
            for given in [[laugh, fire], [laugh, fire, clap], [laugh, laugh, laugh]] {
                view.show(ViewerReactions(given), animated: false)
                view.layoutIfNeeded()
                #expect(view.debugTiles.map { $0.emote?.id } == given.map { Optional($0) })
                #expect(view.subviews.elementsEqual(view.debugTiles), "not in the order given")
                let masks = view.debugTiles.map { $0.layer.mask != nil }
                #expect(masks == given.indices.map { $0 < given.count - 1 })
                #expect(view.center == CGPoint(x: 100, y: 100))
                #expect(view.bounds.width == CGFloat(20 + 15 * (given.count - 1)))
            }
            view.room = 42
            view.layoutIfNeeded()
            #expect(view.bounds.width == 42 && view.center.x == 100, "past its room")
            view.show(.none, animated: false)
            #expect(view.subviews.isEmpty)
        }
    }

    /// The cut follows the front one's own shape, grown by the gap: gone under
    /// it and just past it, whole further off, where a round cut would bite.
    @Test func theCutFollowsTheOutline() throws {
        // A front whose picture is its lower half only.
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let half = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40), format: format).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 20, width: 40, height: 20))
        }
        let still = try #require(half.cgImage)
        let front = CGRect(x: 10, y: 0, width: 20, height: 20)
        let size = CGSize(width: 20, height: 20)
        func alpha(_ mask: CGImage, _ x: CGFloat, _ y: CGFloat) throws -> CGFloat {
            var pixel: [UInt8] = [0, 0, 0, 0]
            let context = try #require(CGContext(
                data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            let height = CGFloat(mask.height)
            context.draw(mask, in: CGRect(
                x: -(x * 2).rounded(.down), y: (y * 2).rounded(.down) + 1 - height,
                width: CGFloat(mask.width), height: height
            ))
            return CGFloat(pixel[3]) / 255
        }
        let shaped = try #require(EmoteCut.mask(size: size, fronts: [(still, front)], gap: 1.5, scale: 2))
        #expect(try alpha(shaped, 15, 15) < 0.05, "still drawn under the front one")
        #expect(try alpha(shaped, 9.2, 15) < 0.05, "no gap beside it")
        #expect(try alpha(shaped, 6, 15) > 0.95)
        #expect(try alpha(shaped, 15, 5) > 0.95, "cut where the front one has nothing")
        // Its art still on its way: a disc.
        let disc = try #require(EmoteCut.mask(size: size, fronts: [(nil, front)], gap: 1.5, scale: 2))
        #expect(try alpha(disc, 18, 10) < 0.05 && alpha(disc, 2, 10) > 0.95)
        #expect(EmoteCut.mask(size: size, fronts: [(still, front.offsetBy(dx: 40, dy: 0))], gap: 1.5, scale: 2) == nil)
    }
}
