import Testing
import UIKit
@testable import CoreNavigation
@testable import Transitions

/// The landing on the source (#2646): the travel arrives on the landing's own
/// shape, and the bounce after it, when there is one, is a uniform scale.
///
/// ⚠️ ON THE FLIGHT'S POSES, IN A WINDOW. The landing is built by the same
/// `ZoomFlight.land(with:travel:)` the tap-back and the released grab run, on a
/// paused property animator scrubbed through its progress, and what is read is
/// the card's PRESENTATION — the bounds the travel drew and the scale the
/// bounce drew, the two halves of what the viewer sees.
@MainActor
struct ZoomLandingBounceTests {
    private let page = CGRect(x: 0, y: 0, width: 402, height: 874)
    private let roundMarker = CGRect(x: 300, y: 600, width: 48, height: 48)
    private let squareTile = CGRect(x: 20, y: 300, width: 130, height: 130)
    private let landscapeTile = CGRect(x: 140, y: 420, width: 240, height: 135)

    /// What the viewer sees of the card at one instant: its drawn size and the
    /// scale on each axis.
    private struct Drawn {
        let width: CGFloat
        let height: CGFloat
        let scaleX: CGFloat
        let scaleY: CGFloat
        var center: CGPoint = .zero
        /// The drawn edges: left, right, top, bottom.
        var edges: [CGFloat] {
            [center.x - width / 2, center.x + width / 2, center.y - height / 2, center.y + height / 2]
        }
    }

    /// The landing from `page` onto `landing`, scrubbed: one sample per
    /// progress step.
    private func landing(
        onto landing: CGRect, bounce: ZoomLandingBounce, steps: Int = 200
    ) throws -> [(progress: CGFloat, drawn: Drawn)] {
        let card = LandingCard(restingCornerRadius: min(landing.width, landing.height) / 2)
        let window = UIWindow(frame: page)
        window.isHidden = false
        defer { window.isHidden = true }
        let flight = ZoomFlight.build(
            source: LandingSource(card: card), destination: nil, sourceFrame: landing, pageFrame: page
        )
        window.addSubview(flight.shadow)
        window.addSubview(flight.card)
        flight.poseAsPage(cornerRadius: 55)
        window.layoutIfNeeded()
        let animator = HeroTiming.animator(.close)
        animator.addAnimations { flight.land(with: bounce) { flight.poseAtSource(at: landing) } }
        animator.pauseAnimation()
        defer { animator.stopAnimation(true) }
        var samples: [(CGFloat, Drawn)] = []
        for step in 0...steps {
            let progress = CGFloat(step) / CGFloat(steps)
            animator.fractionComplete = progress
            CATransaction.flush()
            let presented = try #require(flight.card.layer.presentation())
            let shadow = try #require(flight.shadow.layer.presentation())
            let transform = presented.transform
            let scaleX = hypot(transform.m11, transform.m12), scaleY = hypot(transform.m21, transform.m22)
            // The shadow wears the card's scale, frame for frame.
            #expect(abs(hypot(shadow.transform.m11, shadow.transform.m12) - scaleX) < 0.0001)
            samples.append((progress, Drawn(
                width: presented.bounds.width * scaleX, height: presented.bounds.height * scaleY,
                scaleX: scaleX, scaleY: scaleY, center: presented.position
            )))
        }
        return samples
    }

    /// The acceptance criterion, on three landing shapes, for a landing that
    /// bounces: from the moment the travel arrives, the drawn width / height
    /// is the landing's own, 1.00 ± 0.02 of it — a round marker stays round —
    /// and the travel before it never passes the landing on either axis.
    @Test(arguments: [0, 1, 2])
    func aPortraitPageLandsInItsTargetsShape(shape: Int) throws {
        let target = [roundMarker, squareTile, landscapeTile][shape]
        let bounce = ZoomLandingBounce(depth: 0.05)
        let samples = try landing(onto: target, bounce: bounce)
        let ratio = target.width / target.height
        var arrived = 0
        for (progress, drawn) in samples {
            if progress >= bounce.travelShare {
                arrived += 1
                let relative = (drawn.width / drawn.height) / ratio
                #expect(abs(relative - 1) <= 0.02, "w/h \(relative) of the landing's at progress \(progress)")
            } else {
                #expect(drawn.width >= target.width - 0.01 && drawn.height >= target.height - 0.01,
                        "the travel passed the landing at progress \(progress): \(drawn.width) x \(drawn.height)")
            }
            #expect(abs(drawn.scaleX - drawn.scaleY) < 0.0001, "a non-uniform scale at progress \(progress)")
        }
        #expect(arrived > 5, "no sample after the arrival")
        // It arrives exactly on the landing rect, then bounces from it.
        let atArrival = try #require(samples.first { $0.progress >= bounce.travelShare })
        #expect(abs(atArrival.drawn.width / atArrival.drawn.scaleX - target.width) < 0.01)
        #expect(abs(atArrival.drawn.height / atArrival.drawn.scaleY - target.height) < 0.01)
    }

    /// #3063 (the owner's 60 fps film of a close onto the heard face): the
    /// travel arrived at 0.75 of the curve still dropping ~50 pt of height a
    /// frame, then stopped dead on the face — read as the face appearing in
    /// one frame, the card a size and a crop too big just before. From a
    /// page onto a face, the drivers' landing arrives late enough that no
    /// edge arrives faster than the dip then carries it on: per step of the
    /// progress (the curve's own speed is common to both sides), the step
    /// into the dip keeps at least 0.8 of the step that arrived.
    @Test(arguments: [
        CGRect(x: 119, y: 435, width: 147, height: 183), CGRect(x: 300, y: 600, width: 48, height: 48),
        CGRect(x: 20, y: 120, width: 60, height: 60)
    ])
    func aBouncingTravelFlowsIntoItsDipWithoutStopping(face: CGRect) throws {
        let bounce = ZoomLandingBounce.landing(.bounces, reducesMotion: false, from: page, onto: face)
        #expect(bounce.travelShare > ZoomLandingBounce.bounceArrival && bounce.depth > 0)
        let samples = try landing(onto: face, bounce: bounce, steps: 1000)
        let arrival = try #require(samples.firstIndex { $0.progress >= bounce.travelShare })
        let into = samples[arrival - 1].drawn.edges, at = samples[arrival].drawn.edges
        let after = samples[arrival + 1].drawn.edges
        let arriving = (0..<4).map { abs(at[$0] - into[$0]) }
        let edge = try #require(arriving.indices.max { arriving[$0] < arriving[$1] })
        let carried = abs(after[edge] - at[edge])
        #expect(carried >= 0.8 * arriving[edge], "edge \(edge): \(arriving[edge]) pt a step arriving, \(carried) after")
        let last = try #require(samples.last)
        #expect(abs(last.drawn.width - face.width) < 0.01 && abs(last.drawn.height - face.height) < 0.01)
    }

    /// The arrival the continuity asks (#3063), pure: a page onto the heard
    /// face arrives at ~0.976 of the curve; a release that is nearly home
    /// keeps `bounceArrival`; no start, `bounceArrival`; never past
    /// `latestArrival`; a settling landing is untouched.
    @Test func aLongTravelArrivesLateOnTheCurve() {
        let heard = CGRect(x: 119, y: 435, width: 147, height: 183)
        let late = ZoomLandingBounce.landing(.bounces, reducesMotion: false, from: page, onto: heard)
        #expect((0.97...0.98).contains(late.travelShare), "arrives at \(late.travelShare)")
        let near = heard.insetBy(dx: -2, dy: -2)
        let home = ZoomLandingBounce.landing(.bounces, reducesMotion: false, from: near, onto: heard)
        #expect(home.travelShare == ZoomLandingBounce.bounceArrival)
        #expect(ZoomLandingBounce.landing(.bounces, reducesMotion: false, onto: heard).travelShare == 0.75)
        let far = CGRect(x: 0, y: 0, width: 4000, height: 8000)
        let dot = CGRect(x: 10, y: 10, width: 20, height: 20)
        let tiny = ZoomLandingBounce.landing(.bounces, reducesMotion: false, from: far, onto: dot)
        #expect(tiny.travelShare == ZoomLandingBounce.latestArrival)
        #expect(ZoomLandingBounce.landing(.settles, reducesMotion: false, from: page, onto: heard) == .settles)
        #expect(ZoomLandingBounce.landing(.bounces, reducesMotion: true, from: page, onto: heard) == .settles)
    }

    /// The zoom hero's landing without a bounce (#3005, #2934): its travel
    /// takes the WHOLE landing, so the hero's curve eases it into place — it
    /// is not on the face yet at 0.9, where the old landing cut it off
    /// still moving — never passes the face and is never smaller than it.
    @Test func aSettlingLandingEasesOntoItsFaceAtTheEnd() throws {
        let settles = ZoomLandingBounce.settles
        #expect(settles.depth == 0 && settles.keyframes.isEmpty && settles.travelShare == 1)
        let samples = try landing(onto: roundMarker, bounce: settles)
        for (progress, drawn) in samples {
            #expect(abs(drawn.scaleX - 1) < 0.0001 && abs(drawn.scaleY - 1) < 0.0001, "a dip at \(progress)")
            #expect(drawn.width >= roundMarker.width - 0.01 && drawn.height >= roundMarker.height - 0.01,
                    "\(drawn.width) × \(drawn.height) at \(progress)")
        }
        let beforeEnd = try #require(samples.first { $0.progress >= 0.9 })
        #expect(beforeEnd.drawn.width > roundMarker.width + 1, "on the face already at \(beforeEnd.progress)")
        let last = try #require(samples.last)
        #expect(abs(last.drawn.width - roundMarker.width) < 0.01 && abs(last.drawn.height - roundMarker.height) < 0.01)
    }

    /// #3006: a source that says nothing lands without a bounce — the
    /// default, read through the existential as the drivers read it.
    @Test func aPlainSourceLandsWithoutABounce() {
        let source: any ZoomTransitionSource = LandingSource(card: LandingCard(restingCornerRadius: 24))
        #expect(source.zoomLanding == .settles)
        #expect(ZoomLandingBounce.landing(source.zoomLanding, reducesMotion: false) == .settles)
    }

    /// #3006: a source asking for the bounce dips shallow — `heroDip`, 4–5 %,
    /// uniformly — never above its size, and is back at EXACTLY its size by
    /// the end of the landing, where the tap-back hands over. Reduce Motion
    /// settles.
    @Test func aBouncingLandingDipsShallowAndEndsAtExactlyItsSize() throws {
        #expect((0.04...0.05).contains(ZoomLandingBounce.standardHeroDip))
        #expect(ZoomLandingBounce.heroDip == ZoomLandingBounce.standardHeroDip)
        #expect(ZoomLandingBounce.landing(.bounces, reducesMotion: true) == .settles)
        let bounce = ZoomLandingBounce.landing(.bounces, reducesMotion: false)
        #expect(bounce.depth == ZoomLandingBounce.heroDip && bounce.travelShare == ZoomLandingBounce.bounceArrival)
        let end = try #require(bounce.keyframes.last)
        #expect(abs(end.start + end.duration - 1) < 1e-9 && end.scale == 1)
        let samples = try landing(onto: roundMarker, bounce: bounce)
        let deepest = try #require(samples.map(\.drawn.scaleX).min())
        #expect(abs(deepest - (1 - ZoomLandingBounce.heroDip)) < 0.005, "deepest \(deepest)")
        for (progress, drawn) in samples {
            #expect(drawn.scaleX <= 1 + 1e-6 && abs(drawn.scaleX - drawn.scaleY) < 0.0001, "at \(progress)")
        }
        let last = try #require(samples.last)
        #expect(abs(last.drawn.scaleX - 1) < 0.0001 && abs(last.drawn.width - roundMarker.width) < 0.01)
    }

    /// #3006, tuned on the owner's device (2026-12-18): a bouncing landing dips
    /// `bounceMinPoints` (5 pt) at least: 4.5 % of a 48 pt face was two points,
    /// unseen. A big face dips its share.
    @Test func aBouncingLandingDipsFivePointsAtLeast() {
        #expect(ZoomLandingBounce.bounceArrival == 0.75)
        #expect(ZoomLandingBounce.bounceMinPoints == 5)
        let face = CGSize(width: 48, height: 48)
        let small = ZoomLandingBounce.landing(.bounces, reducesMotion: false, onto: CGRect(origin: .zero, size: face))
        #expect(abs(small.depth * face.width - 5) < 1e-9, "a 48 pt face dipped \(small.depth * face.width) pt")
        let big = CGRect(x: 0, y: 0, width: 134, height: 168)
        let heard = ZoomLandingBounce.landing(.bounces, reducesMotion: false, onto: big)
        #expect(heard.depth == ZoomLandingBounce.heroDip, "a big face's dip is no longer its share")
    }

    /// Reduce Motion: no bounce at all, even for a source that asks for one.
    @Test func reduceMotionLandsWithoutABounce() throws {
        let still = ZoomLandingBounce.landing(.bounces, reducesMotion: true, onto: roundMarker)
        #expect(still.depth == 0 && still.keyframes.isEmpty)
        let samples = try landing(onto: roundMarker, bounce: still)
        for (progress, drawn) in samples {
            #expect(abs(drawn.scaleX - 1) < 0.0001)
            // Home at the arrival, and resting there.
            if progress >= still.travelShare {
                #expect(abs(drawn.width - roundMarker.width) < 0.01 && abs(drawn.height - roundMarker.height) < 0.01)
            }
        }
    }

    /// #3130 (the owner's device, 2026-12-23: the close is slow, "no longer
    /// snappy") with #3063's guarantee kept: a close, run at 60 fps on its own
    /// clock from the page onto a face or a tile, is at rest within 0.22 s of
    /// the release, bounce included, and it never stops dead — whatever the
    /// frames' phase. The last frame that moves at all moves under 8 pt, and a
    /// frame that moves more is followed by one that still moves a quarter.
    @Test(arguments: [
        CGRect(x: 119, y: 435, width: 147, height: 183), CGRect(x: 300, y: 600, width: 48, height: 48),
        CGRect(x: 20, y: 120, width: 60, height: 60), CGRect(x: 20, y: 300, width: 130, height: 173)
    ], [HeroLanding.bounces, .settles])
    func aCloseIsAtRestInTwentyTwoHundredthsWithoutADeadStop(target: CGRect, asked: HeroLanding) throws {
        #expect(HeroTiming.closeDuration <= 0.22)
        let bounce = ZoomLandingBounce.landing(asked, reducesMotion: false, from: page, onto: target)
        let samples = try landing(onto: target, bounce: bounce, steps: 2000).map(\.drawn.edges)
        for phase in stride(from: 0, to: 1, by: 0.1) {
            var frames: [[CGFloat]] = []
            for frame in 0...20 {
                let time = min((Double(frame) + phase) / 60 / HeroTiming.closeDuration, 1)
                let progress = HeroTiming.progress(atTime: CGFloat(time))
                frames.append(samples[Int((progress * 2000).rounded())])
            }
            let moves = zip(frames, frames.dropFirst()).map { from, to in
                zip(from, to).map { abs($1 - $0) }.max() ?? 0
            }
            // Under half a point is stillness to the eye.
            let last = try #require(moves.lastIndex { $0 > 0.5 })
            #expect(moves[last] < 8, "\(moves[last]) pt in the last moving frame, phase \(phase): \(moves)")
            #expect((Double(last) + phase) / 60 <= 0.22, "still moving at \((Double(last) + phase) / 60) s")
            for (now, next) in zip(moves, moves.dropFirst()) where now >= 8 {
                #expect(next >= now / 4, "stopped dead: \(now) then \(next) pt a frame, phase \(phase)")
            }
        }
    }

    /// The keyframes draw the curve the model states, and the bounce covers
    /// the progress from the arrival to the end without a gap.
    @Test func theKeyframesTileTheBounce() {
        let bounce = ZoomLandingBounce(depth: 0.08)
        let keys = bounce.keyframes
        #expect(abs((keys.first?.start ?? 0) - Double(ZoomLandingBounce.bounceArrival)) < 1e-9)
        #expect(abs((keys.last.map { $0.start + $0.duration } ?? 0) - 1) < 1e-9)
        for (earlier, later) in zip(keys, keys.dropFirst()) {
            #expect(abs(earlier.start + earlier.duration - later.start) < 1e-9)
        }
        for key in keys {
            #expect(abs(key.scale - bounce.scale(atProgress: CGFloat(key.start + key.duration))) < 1e-9)
        }
        #expect(abs((keys.last?.scale ?? 0) - 1) < 1e-9)
    }
}

// MARK: - Stage doubles

private final class LandingSource: NSObject, ZoomTransitionSource {
    private let card: LandingCard
    init(card: LandingCard) { self.card = card }
    func zoomHeroFrame(in container: UICoordinateSpace) -> CGRect { .zero }
    var zoomSourceIsOnScreen: Bool { true }
    func makeZoomFlightCard() -> any ZoomFlightCard { card }
    func setZoomSourceHidden(_ hidden: Bool) {}
}

private final class LandingCard: UIView, ZoomFlightCard {
    private let restingCornerRadius: CGFloat
    init(restingCornerRadius: CGFloat) {
        self.restingCornerRadius = restingCornerRadius
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("unused") }

    var zoomRestingCornerRadius: CGFloat { restingCornerRadius }
    var zoomRestingChrome: UIView? { nil }
    func setZoomCornerRadius(_ radius: CGFloat) { layer.cornerRadius = radius }
    var zoomLiveMediaSurface: UIView? { nil }
    func adoptZoomLiveMediaView(_ view: UIView) {}
    func adoptZoomLiveMedia(_ mirror: (UIView) -> Bool) {}
    func prepareZoomLiveMediaForFlight(destinationSize: CGSize) {}
}
