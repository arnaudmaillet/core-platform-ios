import DesignSystem
import UIKit

// ONE FIELD, FIXED TO THE KEYS (#3170, the owner 2026-12-25: « le même input
// … toujours au dessus du clavier comme s'il était fixé/accroché »).
//
//     in the bar        ( Add a comment…              ) (💬→ 27)
//     on the keys   (◉) ( Comment as …            ☺ ) (🎙)
//
// - The composer's own field takes the bar field's capsule and words
//   (`LentField`, `CommentsInputBar+Docking`), and that one draws nothing
//   until it is given back: one capsule, never two.
// - It stands ON THE KEYBOARD GUIDE, `sm` over the keys, and on nothing else:
//   one animation carries both. In the bar it is held `slack` points over
//   that ride (`KeysPath.lift`), until the keys reach it; from there the
//   distance is constant. The way down is the same path backwards.
// - An `inputAccessoryView` was measured beside it and rides no closer: its
//   container is this app's (`UITextEffectsWindow`), with the guide's very
//   animation and start, and it grows the frame every other composer follows.
//   What parted the field from the keys is WHEN the ride is committed
//   (`rideKeys`).
// - What surrounds the field — its bubbles, the emote button, the accessory
//   row — comes once the field has left the bar, and is gone before the way
//   down crosses the author's row.
extension QuickComposer {
    /// The surroundings' coming, once the keys are most of the way up.
    static let surroundingsWait: TimeInterval = 0.08
    static let surroundingsCome: TimeInterval = 0.2
    /// Their going: over before the field reaches the author's row, 0.09 s
    /// into the keys' way down.
    static let surroundingsGo: TimeInterval = 0.08
    static let withoutKeysDuration: TimeInterval = 0.25

    /// The composer's field over `view`'s capsule, in its place in the bar.
    func takeOver(_ view: UIView) {
        let field = (view as? any LentField) ?? PlainLentField(standingFor: view)
        source = field
        measureCapsule(atRest: false)
        bar.takeRestingWords(field.restingWords)
        keysPath = KeysPath()
        standsWithoutKeys = false
        UIView.performWithoutAnimation {
            stand(inTheBar: true)
            host.layoutIfNeeded()
            showSurroundings(false)
            rider.transform = CGAffineTransform(translationX: 0, y: -slack)
        }
        bar.showRestingWords(true, animated: false)
        field.isLent = true
    }

    /// The bar's capsule: where it is drawn as it is taken over, under a finger
    /// maybe, or where it rests (`atRest`), which is where the field goes back.
    func measureCapsule(atRest: Bool = true) {
        if let capsule = atRest ? source?.capsuleAtRest : source?.capsuleInWindow { restingCapsule = capsule }
        slack = host.bounds.height - Spacing.sm - restingCapsule.maxY
    }

    /// The field back in the bar.
    ///
    /// ⚠️ THE ONE FOR THE OTHER IN ONE COMMIT, with nothing else in it: the bar
    /// lays its glass out at once, the composer hides, and only then is it
    /// taken down. With all of it in one transaction a frame showed no field
    /// at all; with the composer held a frame longer, two glasses flashed.
    func giveBack() {
        guard let source else { return }
        source.isLent = false
        source.neighbour?.isLent = false
        host.window?.layoutIfNeeded()
        host.isHidden = true
        CATransaction.flush()
        self.source = nil
    }

    /// The composer at rest for the next time, off the window.
    func undress() {
        host.isHidden = false
        rider.isHidden = false
        standsWithoutKeys = false
        keysPath = KeysPath()
        rider.layer.removeAnimation(forKey: Self.liftKey)
        rider.transform = .identity
        bar.dockField(height: nil)
        bar.showRestingWords(false, animated: false)
        bar.takeRestingWords(nil)
        // A take's mic and bin, left as they were for their way out.
        bar.wearRestingFace()
        if bar.voiceOverlay == nil { bar.showVoiceDelete(nil) }
        showSurroundings(true)
        (barLeading, barTrailing) = (nil, nil)
    }

    /// The composer's edges and its field's shape: the bar's capsule, or its
    /// own margins on the keys.
    func stand(inTheBar docked: Bool) {
        bar.dockField(height: docked ? restingCapsule.height : nil)
        guard docked else {
            barLeading?.constant = Spacing.lg
            barTrailing?.constant = -Spacing.lg
            return
        }
        stand(fieldAt: edges(of: restingCapsule))
    }

    /// How far in from the host's edges `rect` starts and ends.
    func edges(of rect: CGRect) -> (leading: CGFloat, trailing: CGFloat) {
        let (left, right) = (rect.minX, host.bounds.width - rect.maxX)
        return host.effectiveUserInterfaceLayoutDirection == .rightToLeft ? (right, left) : (left, right)
    }

    /// The composer's edges that put its FIELD so far in from the host's.
    func stand(fieldAt edges: (leading: CGFloat, trailing: CGFloat)) {
        // What the bar keeps before and after its field, as it stands now.
        bar.layoutIfNeeded()
        let field = bar.field.frame
        let (left, right) = (field.minX, bar.bounds.width - field.maxX)
        let rightToLeft = host.effectiveUserInterfaceLayoutDirection == .rightToLeft
        barLeading?.constant = edges.leading - (rightToLeft ? right : left)
        barTrailing?.constant = (rightToLeft ? left : right) - edges.trailing
    }

    /// The keys go `height` points up the screen: the composer with them, to
    /// its place over them or down to the bar.
    ///
    /// ⚠️ THE RIDE IS COMMITTED ALONE AND AT ONCE, before the field's shape, the
    /// glass and the words. The keys are drawn by another process, which does
    /// not wait for this one: with the rest in the same transaction the ride
    /// showed up to 2 frames after the keys had left, in a third of the first
    /// openings (the simulator); one frame on the owner's iPhone, the field
    /// 26 pt under them.
    ///
    /// ⚠️ LATE LESS OFTEN, NOT NEVER, and only the first time a process raises
    /// the keys (the simulator, 2026-12-25): 7 openings of 69. The ride is
    /// committed on time, and drawn some 60 ms late. Tried, none to zero: the
    /// keys asked for a frame or two later (3 of 23), the text input loaded
    /// ahead (1 of 57, for a held main thread), a window over the keys' (they
    /// draw over it all the same).
    func rideKeys(up: Bool, height: CGFloat, duration: TimeInterval, curve: UIView.AnimationOptions) {
        let start = CACurrentMediaTime()
        // The bar may have laid out anew meanwhile (its count arrived).
        if !up { measureCapsule() }
        let onTheKeysCurve = { (change: @escaping () -> Void) in
            UIView.animate(
                withDuration: duration, delay: 0, options: [curve, .beginFromCurrentState], animations: change
            )
        }
        // The keyboard guide alone has moved.
        onTheKeysCurve { self.host.layoutIfNeeded() }
        keysPath.move(to: height, at: start, duration: duration)
        if standsWithoutKeys {
            // The keys come after all, under a field already up.
            standsWithoutKeys = false
            onTheKeysCurve { self.rider.transform = .identity }
        } else {
            followLift(from: start)
        }
        if duration > 0 { CATransaction.flush() }
        let shape = {
            self.stand(inTheBar: !up)
            self.host.layoutIfNeeded()
        }
        if up || duration <= 0 {
            onTheKeysCurve(shape)
        } else {
            // ⚠️ IN THE BAR'S SHAPE BY THE TIME IT LANDS. The keys have 0.2 s left
            // to go then, and on their curve the capsule slid 4 pt further in
            // the bar (the owner's iPhone, 2026-12-25).
            let landing = keysPath.landing(slack: slack, from: start) - start
            UIView.animate(
                withDuration: max(Self.surroundingsGo, landing), delay: 0,
                options: FieldDocking.ownPace.union(.curveEaseOut), animations: shape
            )
        }
        dress(up: up, animated: duration > 0)
    }

    /// The words and the surroundings of the place it goes to; keys that only
    /// change height (the emote panel) change none.
    private func dress(up: Bool, animated: Bool) {
        guard bar.docking.surrounds != up else { return }
        bar.showRestingWords(!up, animated: animated)
        guard animated else { return showSurroundings(up) }
        UIView.animate(
            withDuration: up ? Self.surroundingsCome : Self.surroundingsGo, delay: up ? Self.surroundingsWait : 0,
            options: FieldDocking.ownPace.union(up ? .curveEaseInOut : .curveEaseOut)
        ) { self.showSurroundings(up) }
    }

    private func showSurroundings(_ shown: Bool) {
        bar.showSurroundings(shown ? .all : [])
        accessoryRow.setShown(shown && bar.voiceOverlay == nil)
    }

    private static let liftKey = "keys-lift"

    /// The lift over the ride, sampled off the keys' own path: whatever the
    /// keys were doing when they turned round, the field goes on from where
    /// it stands.
    private func followLift(from start: CFTimeInterval) {
        let lifts = keysPath.lifts(slack: slack, from: start)
        rider.layer.removeAnimation(forKey: Self.liftKey)
        // ⚠️ The keyboard's notifications come inside UIKit's own animation: a
        // transform set here would ride its curve on top of the lift.
        UIView.performWithoutAnimation {
            rider.transform = CGAffineTransform(translationX: 0, y: -(lifts.last ?? 0))
        }
        guard keysPath.end > start, Set(lifts).count > 1 else { return }
        let ride = CAKeyframeAnimation(keyPath: "transform.translation.y")
        ride.values = lifts.map { -$0 }
        ride.calculationMode = .linear
        ride.duration = keysPath.end - start
        // Drawn from the first frame, as the keys' own animation.
        ride.fillMode = .backwards
        rider.layer.add(ride, forKey: Self.liftKey)
    }

    // MARK: - No keys

    /// ⚠️ NO KEYS CAME (a hardware keyboard): the composer waits for them in
    /// the bar's capsule — it would never show (the simulator, 2026-12-23).
    /// It rises over its place in the bar instead; the field there stays
    /// lent: still one field.
    func standWithoutKeys(duration: TimeInterval) {
        guard isPresented, keysPath.target == 0, !isLeaving, source != nil else { return }
        standsWithoutKeys = true
        isKeyboardUp = false
        step(lift: slack + restingCapsule.height + Spacing.md, up: true, duration: duration)
    }

    /// Back into the bar, no keys to ride.
    func returnWithoutKeys(then done: @escaping () -> Void) {
        measureCapsule()
        step(lift: slack, up: false, duration: Self.withoutKeysDuration, then: done)
    }

    private func step(lift: CGFloat, up: Bool, duration: TimeInterval, then done: (() -> Void)? = nil) {
        UIView.animate(withDuration: duration, delay: 0, options: [.beginFromCurrentState, .curveEaseInOut]) {
            self.stand(inTheBar: !up)
            self.host.layoutIfNeeded()
            self.rider.transform = CGAffineTransform(translationX: 0, y: -lift)
        } completion: { _ in done?() }
        dress(up: up, animated: duration > 0)
    }

    /// Whether a touch at `point`, in the host, is the field's while it goes
    /// back: where it is drawn now, or where it lands.
    func fieldCatches(_ point: CGPoint) -> Bool {
        guard source != nil else { return false }
        let drawn = bar.field.layer.presentation().map { $0.convert($0.bounds, to: host.layer.presentation()) }
        return restingCapsule.contains(point) || drawn?.contains(point) == true
    }
}

/// Any other view a composer rises from: its bounds the capsule, no words.
private final class PlainLentField: LentField {
    private weak var view: UIView?
    private let alphaBefore: CGFloat

    init(standingFor view: UIView) {
        self.view = view
        alphaBefore = view.alpha
    }

    var capsuleInWindow: CGRect? { view.flatMap { view in view.window.map { view.convert(view.bounds, to: $0) } } }
    var restingWords: LentFieldWords? { nil }
    var isLent = false {
        didSet { view?.alpha = isLent ? 0 : alphaBefore }
    }
}
