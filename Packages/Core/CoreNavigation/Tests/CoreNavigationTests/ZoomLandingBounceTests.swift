import Testing
import UIKit
@testable import CoreNavigation
@testable import Transitions

/// The landing on the source (#2646): the travel arrives on the landing's own
/// shape, and the bounce after it is a uniform scale.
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
        let animator = UIViewPropertyAnimator(
            duration: ZoomFlight.springDuration, timingParameters: ZoomLandingBounce.timing
        )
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
                scaleX: scaleX, scaleY: scaleY
            )))
        }
        return samples
    }

    /// The acceptance criterion, on three landing shapes: from the moment the
    /// travel arrives, the drawn width / height is the landing's own, 1.00 ±
    /// 0.02 of it — a round marker stays round — and the travel before it
    /// never passes the landing on either axis.
    @Test(arguments: [0, 1, 2])
    func aPortraitPageLandsInItsTargetsShape(shape: Int) throws {
        let target = [roundMarker, squareTile, landscapeTile][shape]
        let bounce = ZoomLandingBounce(springVelocity: ZoomFlight.springVelocity, reducesMotion: false)
        let samples = try landing(onto: target, bounce: bounce)
        let ratio = target.width / target.height
        var arrived = 0
        for (progress, drawn) in samples {
            if progress >= ZoomLandingBounce.arrival {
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
        let atArrival = try #require(samples.first { $0.progress >= ZoomLandingBounce.arrival })
        #expect(abs(atArrival.drawn.width / atArrival.drawn.scaleX - target.width) < 0.01)
        #expect(abs(atArrival.drawn.height / atArrival.drawn.scaleY - target.height) < 0.01)
    }

    /// The dip is one constant relative to the landing size: the same on both
    /// axes, 0.92 of the landing at a tap, and back to exactly 1 at the end.
    @Test func theDipIsTheSameOnBothAxesAndComesBack() throws {
        let bounce = ZoomLandingBounce(springVelocity: ZoomFlight.springVelocity, reducesMotion: false)
        #expect(bounce.depth == ZoomLandingBounce.dip)
        #expect(abs(ZoomLandingBounce.dip - 0.08) < 0.0001)
        let samples = try landing(onto: roundMarker, bounce: bounce)
        let deepest = try #require(samples.min { $0.drawn.scaleX < $1.drawn.scaleX })
        #expect(abs(deepest.drawn.scaleX - (1 - ZoomLandingBounce.dip)) < 0.005)
        #expect(abs(deepest.drawn.width / roundMarker.width - deepest.drawn.height / roundMarker.height) < 0.001)
        let last = try #require(samples.last)
        #expect(abs(last.drawn.scaleX - 1) < 0.0001 && abs(last.drawn.width - roundMarker.width) < 0.01)
    }

    /// A hand's fling dips deeper than a tap, still uniformly; the deepest a
    /// fling can go is capped.
    @Test func aFlingDipsDeeperThanATap() throws {
        let tap = ZoomLandingBounce(springVelocity: ZoomFlight.springVelocity, reducesMotion: false)
        let fling = ZoomLandingBounce(springVelocity: 2.5, reducesMotion: false)
        let gentle = ZoomLandingBounce(springVelocity: 0, reducesMotion: false)
        #expect(fling.depth > tap.depth)
        #expect(gentle.depth == tap.depth, "a gentle release lands like a tap")
        #expect(ZoomLandingBounce(springVelocity: 50, reducesMotion: false).depth == ZoomLandingBounce.deepestDip)
        let tapped = try landing(onto: roundMarker, bounce: tap)
        let tapLow = try #require(tapped.map(\.drawn.scaleX).min())
        let flung = try landing(onto: roundMarker, bounce: fling)
        let flingLow = try #require(flung.map(\.drawn.scaleX).min())
        #expect(flingLow < tapLow - 0.02, "fling \(flingLow) against tap \(tapLow)")
        for (_, drawn) in flung { #expect(abs(drawn.scaleX - drawn.scaleY) < 0.0001) }
    }

    /// Reduce Motion: no bounce at all, and the travel takes the whole landing.
    @Test func reduceMotionLandsWithoutABounce() throws {
        let still = ZoomLandingBounce(springVelocity: 2.5, reducesMotion: true)
        #expect(still.depth == 0 && still.keyframes.isEmpty)
        let samples = try landing(onto: roundMarker, bounce: still)
        for (progress, drawn) in samples {
            #expect(abs(drawn.scaleX - 1) < 0.0001)
            // Home at the same instant, and resting there.
            if progress >= ZoomLandingBounce.arrival {
                #expect(abs(drawn.width - roundMarker.width) < 0.01 && abs(drawn.height - roundMarker.height) < 0.01)
            }
        }
    }

    /// The keyframes draw the curve the model states, and the bounce covers
    /// the progress from the arrival to the end without a gap.
    @Test func theKeyframesTileTheBounce() {
        let bounce = ZoomLandingBounce(depth: ZoomLandingBounce.dip)
        let keys = bounce.keyframes
        #expect(abs((keys.first?.start ?? 0) - Double(ZoomLandingBounce.arrival)) < 1e-9)
        #expect(abs((keys.last.map { $0.start + $0.duration } ?? 0) - 1) < 1e-9)
        for (earlier, later) in zip(keys, keys.dropFirst()) {
            #expect(abs(earlier.start + earlier.duration - later.start) < 1e-9)
        }
        for key in keys {
            #expect(abs(key.scale - bounce.scale(atProgress: CGFloat(key.start + key.duration))) < 1e-9)
        }
        #expect(abs((keys.last?.scale ?? 0) - 1) < 1e-9)
    }

    /// The landing keeps the flight's timing: on the landing's curve the
    /// travel arrives when the old spring first touched the landing (0.214 s
    /// of 0.42 s, the spring's own solution), never passes it, and follows the
    /// old rise within 0.02 of the travel on the way.
    @Test func theTravelArrivesWhenTheOldSpringTouchedDown() {
        let duration = CGFloat(ZoomFlight.springDuration)
        // The old landing: damping 0.82, push-off 0.6, 20.6 rad/s — the
        // pulsation that puts its first contact where the sampler measured it.
        func oldSpring(_ time: CGFloat) -> CGFloat {
            let damping: CGFloat = 0.82, pulsation: CGFloat = 20.6
            let damped = pulsation * (1 - damping * damping).squareRoot()
            let sine = (ZoomFlight.springVelocity - damping * pulsation) / damped
            return 1 + exp(-damping * pulsation * time) * (-cos(damped * time) + sine * sin(damped * time))
        }
        let contact = (1...420).map { CGFloat($0) / 1000 }.first { oldSpring($0) >= 1 } ?? 0
        #expect(abs(contact - 0.214) < 0.002)
        let atContact = ZoomLandingBounce.progress(atTime: contact / duration)
        #expect(abs(atContact - ZoomLandingBounce.arrival) < 0.01, "arrives at progress \(atContact)")
        var previous: CGFloat = 0
        for step in 1...200 {
            let time = CGFloat(step) / 200
            let progress = ZoomLandingBounce.progress(atTime: time)
            #expect(progress >= previous - 1e-9 && progress <= 1 + 1e-9, "the curve went back or past 1 at \(time)")
            previous = progress
            let seconds = time * duration
            guard seconds < contact else { continue }
            let travel = ZoomLandingBounce.none.travel(atProgress: progress)
            #expect(abs(travel - oldSpring(seconds)) < 0.02, "travel \(travel) against \(oldSpring(seconds)) at \(seconds)s")
        }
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
