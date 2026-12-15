import Testing
import UIKit
@testable import Maps

/// The heard pill follows the swipe (#2948, the owner's revision
/// 2026-12-15): it leaves the heard face as the slide starts, unseen in
/// between, and comes in under the target as the target grows; back with a
/// short release's rewind; a step carries it along the faces' landing; its
/// menu opens only at rest.
struct MapHeardPillMotionTests {
    typealias Motion = MapHeardPillMotion

    func atRest() -> Motion {
        var motion = Motion()
        #expect(motion.landed(sameFace: true) == .arrive)
        #expect(motion.phase == .rest && motion.allowsMenu)
        return motion
    }

    /// Whole on the heard face before the slide, gone from it within its
    /// first third, unseen across the handover, whole on the target with the
    /// target's growth.
    @Test func itLeavesAtTheSlidesStartAndArrivesWithTheTargetsGrowth() {
        #expect(Motion.presence(progress: 0) == .whole)
        #expect(Motion.presence(progress: Motion.leaveSpan.lowerBound) == .whole, "the dead zone: nothing yet")
        let early = Motion.presence(progress: 0.15)
        #expect(!early.onTarget && early.amount > 0.05 && early.amount < 0.95, "already going early in the slide")
        #expect(Motion.presence(progress: Motion.leaveSpan.upperBound).amount == 0)
        let handover = Motion.presence(progress: Motion.handover)
        #expect(handover.onTarget && handover.amount == 0, "the words change faces unseen")
        #expect(Motion.presence(progress: Motion.arriveSpan.lowerBound).amount == 0)
        #expect(Motion.presence(progress: 0.8).onTarget)
        #expect(Motion.presence(progress: 1) == Motion.Presence(onTarget: true, amount: 1))
        #expect(Motion.presence(progress: 1.06).amount == 1, "the rubber band: whole")
    }

    /// The presence only ever falls off the heard face and rises on the
    /// target as the progress grows — so a rewind runs it back the same way.
    @Test func thePresenceIsMonotonicOnEachSide() {
        let steps = stride(from: 0.0, through: 1.0, by: 0.01).map { Motion.presence(progress: $0) }
        let leaving = steps.filter { !$0.onTarget }.map(\.amount)
        let arriving = steps.filter(\.onTarget).map(\.amount)
        #expect(leaving == leaving.sorted(by: >))
        #expect(arriving == arriving.sorted())
        #expect(!leaving.isEmpty && !arriving.isEmpty)
    }

    /// The finger slides: the ride carries it; nothing before the scrub's
    /// start; no menu meanwhile.
    @Test func theSlideCarriesItAndHoldsTheMenu() {
        var motion = atRest()
        #expect(motion.scrub(0) == .none, "under the scrub's start: still at rest")
        #expect(motion.allowsMenu)
        #expect(motion.scrub(0.2) == .scrub)
        #expect(motion.phase == .scrubbing && motion.isStepping && !motion.allowsMenu)
        #expect(motion.scrub(0.9) == .scrub)
        #expect(motion.hide() == .none, "the slide owns it")
        #expect(motion.landed(sameFace: false) == .none, "no placement under the slide")
    }

    /// Released short, it goes back with the faces' rewind, and is at rest
    /// once the rewind ends.
    @Test func aShortReleaseRewindsItBackToTheHeardFace() {
        var motion = atRest()
        _ = motion.scrub(0.7)
        #expect(motion.scrubEnded(commits: false) == .rewind)
        #expect(motion.phase == .rewinding && !motion.allowsMenu)
        #expect(motion.scrub(0.3) == .scrub, "the finger back during the rewind")
        #expect(motion.scrubEnded(commits: false) == .rewind)
        motion.rideEnded(shown: true)
        #expect(motion.phase == .rest && motion.allowsMenu)
    }

    /// A committed release lands it with the faces; the step that follows
    /// it changes nothing; it is at rest on the new face once landed — or
    /// hidden, when it found no face or no words to show there.
    @Test func aCommittedReleaseLandsItWithTheFaces() {
        var motion = atRest()
        _ = motion.scrub(0.8)
        #expect(motion.scrubEnded(commits: true) == .land)
        #expect(motion.stepStarted() == .none, "the step after the release: already landing")
        #expect(motion.phase == .landing && motion.isMoving)
        motion.rideEnded(shown: true)
        #expect(motion.phase == .rest)
        var nowhere = atRest()
        _ = nowhere.stepStarted()
        nowhere.rideEnded(shown: false)
        #expect(nowhere.phase == .hidden)
        #expect(nowhere.landed(sameFace: false) == .arrive, "the heard face at rest brings it")
    }

    /// A step with no scrub (a flick, the rotor, a tap on another face): the
    /// same landing, from the heard face — and from nothing when hidden.
    @Test func aStepWithoutAScrubLandsItToo() {
        var flick = atRest()
        #expect(flick.stepStarted() == .land)
        #expect(flick.isMoving && !flick.allowsMenu)
        var hidden = Motion()
        #expect(hidden.stepStarted() == .land)
        #expect(hidden.scrub(0.5) == .none)
    }

    /// Another post heard at rest (a top-three change): the old pill leaves
    /// and the new one arrives — never a swap of words in place.
    @Test func anotherPostHeardAtRestLeavesThenArrives() {
        var motion = atRest()
        #expect(motion.landed(sameFace: true) == .none)
        #expect(motion.landed(sameFace: false) == .leave)
        #expect(motion.landed(sameFace: true) == .arrive)
    }

    @Test func theMapMovingOnItsOwnHidesIt() {
        var motion = atRest()
        #expect(motion.hide() == .leave)
        #expect(motion.hide() == .none)
        #expect(motion.landed(sameFace: true) == .arrive)
        var landing = atRest()
        _ = landing.stepStarted()
        #expect(landing.hide() == .none, "the step's own glide keeps it")
    }

    /// Its menu asked for short of room (#2948): the map moves under it,
    /// the pill riding its face — the map's own move does not take it away,
    /// and no menu opens until the map rests.
    @Test func theMapsMoveForTheMenuKeepsThePillAndHoldsTheMenuTillItRests() {
        var motion = atRest()
        let started = motion.liftStarted()
        #expect(started && motion.phase == .liftingForMenu)
        #expect(!motion.allowsMenu && motion.isMoving, "no menu, no second press while the map moves")
        #expect(motion.hide() == .none, "the map's move is not one that takes it away")
        #expect(motion.phase == .liftingForMenu)
        #expect(motion.landed(sameFace: true) == .none)
        let landed = motion.liftLanded()
        #expect(landed && motion.phase == .rest && motion.allowsMenu)
        let again = motion.liftLanded()
        #expect(!again, "once")
    }

    /// Only a pill at rest moves the map; a step during the move takes the
    /// pill as usual, and the move's rest then opens nothing.
    @Test func onlyAPillAtRestMovesTheMapAndAStepTakesItMeanwhile() {
        var hidden = Motion()
        let fromHidden = hidden.liftStarted()
        #expect(!fromHidden)
        var scrubbing = atRest()
        _ = scrubbing.scrub(0.4)
        let fromScrub = scrubbing.liftStarted()
        #expect(!fromScrub)
        var lifting = atRest()
        _ = lifting.liftStarted()
        #expect(lifting.stepStarted() == .land)
        let landed = lifting.liftLanded()
        #expect(!landed && lifting.phase == .landing)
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

    /// ⚠️ The owner's recording (#2948, 2026-12-15): the pill arrived under
    /// the new face with the last person's words for ~150 ms. A pill that
    /// has left is hidden, and a button lays its configuration out on a
    /// deferred pass: its label kept the old words until the arrival's
    /// animation, whose glass materialize carried them in. The new words are
    /// laid out the moment they are given, before anything animates.
    @Test func aPillThatLeftTakesItsNewWordsBeforeItArrives() async {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let pill = MapHeardPillView(frame: CGRect(x: 100, y: 400, width: 200, height: MapHeardPillView.height))
        window.addSubview(pill)
        window.isHidden = false
        defer {
            pill.removeFromSuperview()
            window.isHidden = true
        }
        pill.alpha = 1
        pill.isHidden = false
        pill.show(MapHeardPillView.Content(name: "Rita", avatarURL: nil, age: "28w", reason: .topNearby), pipeline: nil)
        pill.layoutIfNeeded()
        #expect(Self.words(in: pill.surface).contains { $0.hasPrefix("Rita") })
        await withCheckedContinuation { done in pill.leave(reduceMotion: false) { done.resume() } }
        #expect(pill.isHidden)
        pill.show(MapHeardPillView.Content(name: "Tom", avatarURL: nil, age: "28w", reason: .friend), pipeline: nil)
        let shown = Self.words(in: pill.surface)
        #expect(shown.contains { $0.hasPrefix("Tom") }, "the new words, laid out: \(shown)")
        #expect(!shown.contains { $0.contains("Rita") }, "never the old words in the pill that arrives: \(shown)")
        let stale = Self.layersAwaitingDisplay(in: pill.surface.layer)
        #expect(stale.isEmpty, "the new words drawn, no old picture left to cross-fade from: \(stale)")
    }

    /// The layers whose picture is not drawn yet: a hidden layer keeps its
    /// last one till it shows.
    private static func layersAwaitingDisplay(in layer: CALayer) -> [String] {
        let name = layer.delegate.map { String(describing: type(of: $0)) } ?? String(describing: type(of: layer))
        return (layer.needsDisplay() ? [name] : [])
            + (layer.sublayers ?? []).flatMap { layersAwaitingDisplay(in: $0) }
    }

    /// A step scrubs its presence: no menu meanwhile; settled whole it is the
    /// glass button at rest, settled gone it is hidden, its glass off.
    @Test func aStepScrubsItsPresenceAndSettlesItWholeOrGone() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let pill = MapHeardPillView(frame: CGRect(x: 100, y: 400, width: 160, height: MapHeardPillView.height))
        window.addSubview(pill)
        window.isHidden = false
        defer {
            pill.removeFromSuperview()
            window.isHidden = true
        }
        pill.show(MapHeardPillView.Content(name: "Léa", avatarURL: nil, age: "2h", reason: .new), pipeline: nil)
        pill.setPresence(0.4, reduceMotion: false)
        #expect(pill.isScrubbingPresence && !pill.isUserInteractionEnabled && !pill.isHidden)
        pill.setPresence(0.9, reduceMotion: false)
        pill.settlePresence(whole: true)
        #expect(!pill.isScrubbingPresence)
        #expect(pill.isMaterialized && pill.alpha > 0.99 && pill.surface.transform == .identity)
        pill.setPresence(0.3, reduceMotion: false)
        pill.settlePresence(whole: false)
        #expect(pill.isHidden && pill.alpha < 0.01 && !pill.isMaterialized)
        #expect(pill.surface.configuration?.attributedTitle != nil, "its words kept for the next face")
    }

    /// The measure behind the scrubbed materialize (#2948), printed for the
    /// record: a paused animator holds the glass's own animations at its
    /// fraction (iOS 27 simulator).
    @Test func measureTheScrubbedMaterialize() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let pill = MapHeardPillView(frame: CGRect(x: 100, y: 400, width: 160, height: MapHeardPillView.height))
        window.addSubview(pill)
        window.isHidden = false
        defer {
            pill.removeFromSuperview()
            window.isHidden = true
        }
        pill.show(MapHeardPillView.Content(name: "Léa", avatarURL: nil, age: "2h", reason: .new), pipeline: nil)
        pill.setPresence(0.5, reduceMotion: false)
        let animations = Self.animations(in: pill.layer)
        print("MAPPILL scrubbed materialize: effect views \(Self.effectViews(in: pill.surface).count), "
              + "animations \(animations.map { "\($0.key) speed \($0.speed)" })")
        let glass = animations.filter { $0.key.hasPrefix("filters.glassBackground") }
        #expect(!glass.isEmpty && glass.allSatisfy { $0.speed == 0 }, "the glass's own filters held at the fraction")
        pill.settlePresence(whole: true)
    }

    private static func words(in view: UIView) -> [String] {
        ((view as? UILabel)?.text.map { [$0] } ?? []) + view.subviews.flatMap { words(in: $0) }
    }

    private static func animations(in layer: CALayer) -> [(key: String, speed: Float)] {
        let own = (layer.animationKeys() ?? []).map { ($0, layer.animation(forKey: $0)?.speed ?? 0) }
        return own.map { (key: $0.0, speed: $0.1) } + (layer.sublayers ?? []).flatMap { animations(in: $0) }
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
