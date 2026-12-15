import Testing
import UIKit
@testable import Maps

/// The heard pill follows the swipe (#2948): it rides the heard face under
/// the threshold, leaves at its tick, comes back under it with ~10 %
/// hysteresis or on a short release, leaves at a step's start and arrives
/// once the step has landed; its menu opens only at rest.
struct MapHeardPillMotionTests {
    func atRest() -> MapHeardPillMotion {
        var motion = MapHeardPillMotion()
        #expect(motion.landed(sameFace: true) == .arrive(riding: nil))
        #expect(motion.phase == .rest && motion.allowsMenu)
        return motion
    }

    @Test func itRidesTheHeardFaceAndEasesWithTheProgress() {
        var motion = atRest()
        #expect(motion.scrub(0) == .follow(scale: 1))
        #expect(motion.scrub(0.5) == .follow(scale: MapHeardPillMotion.scale(progress: 0.5)))
        guard case .follow(let scale) = motion.scrub(0.99) else { Issue.record("it rides"); return }
        #expect(abs(scale - 0.9208) < 1e-9)
        #expect(!motion.allowsMenu, "no menu while the finger slides")
        #expect(MapHeardPillMotion.scale(progress: 1) == MapHeardPillMotion.smallestScale)
    }

    @Test func itLeavesAtTheThresholdsTickAndComesBackUnderItWithHysteresis() {
        var motion = atRest()
        _ = motion.scrub(0.8)
        #expect(motion.scrub(1) == .leave, "at the tick")
        #expect(motion.scrub(1.04) == .none, "the rubber band: still gone")
        #expect(motion.scrub(0.95) == .none, "inside the hysteresis: still gone")
        #expect(motion.scrub(0.89) == .arrive(riding: 0.89), "back under the old face")
        #expect(motion.phase == .riding(progress: 0.89))
        #expect(motion.scrub(0.95) == .follow(scale: MapHeardPillMotion.scale(progress: 0.95)), "no flicker")
    }

    @Test func aShortReleaseBringsItBack() {
        var riding = atRest()
        _ = riding.scrub(0.6)
        #expect(riding.scrubEnded(commits: false) == .settle)
        #expect(riding.phase == .rest)
        var left = atRest()
        _ = left.scrub(1.02)
        #expect(left.scrubEnded(commits: false) == .arrive(riding: nil), "with the faces' rewind")
        #expect(left.allowsMenu)
    }

    /// The step takes it away; it never names the old person under the new
    /// face: it arrives only once the step has landed.
    @Test func aStepTakesItAwayAndTheLandingBringsTheNewOne() {
        var released = atRest()
        _ = released.scrub(0.7)
        #expect(released.scrubEnded(commits: true) == .leave, "a release projected past the reach")
        #expect(released.stepStarted() == .none, "already away")
        #expect(released.scrub(0.2) == .none)
        #expect(released.landed(sameFace: false) == .arrive(riding: nil))
        var past = atRest()
        _ = past.scrub(1.1)
        #expect(past.scrubEnded(commits: true) == .none, "it left at the tick")
        #expect(past.phase == .awayForStep)
        // No scrub: a flick, the rotor, a tap on another face.
        var flick = atRest()
        #expect(flick.stepStarted() == .leave)
        #expect(flick.isMoving && !flick.allowsMenu)
        #expect(flick.landed(sameFace: false) == .arrive(riding: nil))
    }

    /// Another post heard at rest (a top-three change): the old pill leaves
    /// and the new one arrives — never a swap of words in place.
    @Test func anotherPostHeardAtRestLeavesThenArrives() {
        var motion = atRest()
        #expect(motion.landed(sameFace: true) == .none)
        #expect(motion.landed(sameFace: false) == .leave)
        #expect(motion.landed(sameFace: true) == .arrive(riding: nil))
    }

    @Test func theMapMovingOnItsOwnHidesIt() {
        var motion = atRest()
        #expect(motion.hide() == .leave)
        #expect(motion.hide() == .none)
        #expect(motion.landed(sameFace: true) == .arrive(riding: nil))
        var away = atRest()
        _ = away.stepStarted()
        #expect(away.hide() == .none)
    }

    /// Its menu asked for too low (#2948): the map rises under it, the pill
    /// riding its face — the map's own move does not take it away, and no
    /// menu opens until the map rests.
    @Test func theMapsRiseForTheMenuKeepsThePillAndHoldsTheMenuTillItRests() {
        var motion = atRest()
        let started = motion.liftStarted()
        #expect(started && motion.phase == .liftingForMenu)
        #expect(!motion.allowsMenu && motion.isMoving, "no menu, no second press while the map rises")
        #expect(motion.hide() == .none, "the map's rise is not a move that takes it away")
        #expect(motion.phase == .liftingForMenu)
        #expect(motion.landed(sameFace: true) == .none)
        let landed = motion.liftLanded()
        #expect(landed && motion.phase == .rest && motion.allowsMenu)
        let again = motion.liftLanded()
        #expect(!again, "once")
    }

    /// Only a pill at rest lifts; a step during the rise takes the pill as
    /// usual, and the rise's rest then opens nothing.
    @Test func onlyAPillAtRestLiftsAndAStepTakesItMeanwhile() {
        var hidden = MapHeardPillMotion()
        let fromHidden = hidden.liftStarted()
        #expect(!fromHidden)
        var riding = atRest()
        _ = riding.scrub(0.4)
        let fromRiding = riding.liftStarted()
        #expect(!fromRiding)
        var lifting = atRest()
        _ = lifting.liftStarted()
        #expect(lifting.stepStarted() == .leave)
        let landed = lifting.liftLanded()
        #expect(!landed && lifting.phase == .awayForStep)
    }
}

/// The pill's own leaving and arriving (#2948): a scale and a fade on the
/// system glass button, which stays the menu's source (#2928).
@MainActor
struct MapHeardPillViewMotionTests {
    @Test func itStaysASystemGlassButton() {
        let pill = MapHeardPillView(frame: CGRect(x: 0, y: 0, width: 160, height: MapHeardPillView.height))
        #expect(pill.surface.configuration != nil)
        #expect(pill.surface.buttonType == .custom)
    }

    @Test func itLeavesSmallerAndArrivesWhole() async {
        let pill = MapHeardPillView(frame: CGRect(x: 0, y: 0, width: 160, height: MapHeardPillView.height))
        pill.alpha = 1
        pill.isHidden = false
        pill.show(MapHeardPillView.Content(name: "Léa", avatarURL: nil, age: "2h", reason: .new), pipeline: nil)
        let title = pill.surface.configuration?.attributedTitle
        #expect(title != nil && pill.surface.configuration?.image != nil)
        await withCheckedContinuation { done in pill.leave(reduceMotion: false) { done.resume() } }
        #expect(pill.alpha < 0.01 && pill.isHidden)
        #expect(!pill.isUserInteractionEnabled, "no menu from a pill on its way")
        #expect(abs(pill.surface.transform.a - MapHeardPillView.leftScale) < 1e-6)
        #expect(!pill.isMaterialized, "its glass dematerialized")
        await withCheckedContinuation { done in pill.arrive(reduceMotion: false) { done.resume() } }
        #expect(pill.alpha > 0.99 && !pill.isHidden && pill.isUserInteractionEnabled)
        #expect(pill.surface.transform == .identity)
        #expect(pill.isMaterialized, "glass again at rest: the menu morphs out of it (#2928)")
        #expect(pill.surface.configuration?.attributedTitle == title, "its words kept through the glass's swap")
        #expect(pill.surface.configuration?.image != nil)
    }

    @Test func underReduceMotionItCrossFades() async {
        let pill = MapHeardPillView(frame: CGRect(x: 0, y: 0, width: 160, height: MapHeardPillView.height))
        pill.alpha = 1
        pill.isHidden = false
        await withCheckedContinuation { done in pill.leave(reduceMotion: true) { done.resume() } }
        #expect(pill.surface.transform == .identity, "no scale")
        await withCheckedContinuation { done in pill.arrive(reduceMotion: true) { done.resume() } }
        #expect(pill.surface.transform == .identity && pill.alpha > 0.99)
    }

    /// The measure behind the choice (#2948), printed for the record —
    /// `MapHeardPillView`'s notes carry the result: inside an animation, the
    /// button's background effect set to nil animates nothing glass, a glass
    /// effect view's effect set to nil animates nothing, and the configuration
    /// swapped for a plain one animates the glass's own filters out (iOS 27
    /// simulator, 2026-12-15).
    @Test func measureTheGlasssOwnDematerialize() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let pill = MapHeardPillView(frame: CGRect(x: 100, y: 400, width: 160, height: MapHeardPillView.height))
        window.addSubview(pill)
        window.isHidden = false
        pill.layoutIfNeeded()
        let effectsBefore = Self.effectViews(in: pill.surface).count
        UIView.animate(withDuration: 0.3) {
            pill.surface.configuration?.background.visualEffect = nil
            pill.surface.layoutIfNeeded()
        }
        let animated = Self.animationKeys(in: pill.surface.layer)
        print("MAPPILL glass probe: effect views \(effectsBefore) → \(Self.effectViews(in: pill.surface).count),"
              + " animations \(animated)")
        // And the whole configuration swapped for a plain one, glass back on.
        pill.surface.configuration = .glass()
        pill.surface.layoutIfNeeded()
        UIView.animate(withDuration: 0.3) {
            pill.surface.configuration = .plain()
            pill.surface.layoutIfNeeded()
        }
        print("MAPPILL glass probe (plain): effect views \(Self.effectViews(in: pill.surface).count),"
              + " animations \(Self.animationKeys(in: pill.surface.layer))")
        let effect = UIVisualEffectView(effect: UIGlassEffect())
        window.addSubview(effect)
        effect.frame = CGRect(x: 0, y: 0, width: 100, height: 32)
        effect.layoutIfNeeded()
        UIView.animate(withDuration: 0.3) { effect.effect = nil }
        print("MAPPILL glass probe (effect view, nil): animations \(Self.animationKeys(in: effect.layer))")
        window.isHidden = true
        #expect(pill.surface.configuration != nil)
    }

    private static func effectViews(in view: UIView) -> [UIVisualEffectView] {
        ((view as? UIVisualEffectView).map { [$0] } ?? []) + view.subviews.flatMap { effectViews(in: $0) }
    }

    private static func animationKeys(in layer: CALayer) -> [String] {
        (layer.animationKeys() ?? []) + (layer.sublayers ?? []).flatMap { animationKeys(in: $0) }
    }
}
