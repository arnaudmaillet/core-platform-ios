import DesignSystem
import UIKit

// A VOICE TAKE, IN THE ONE FIELD (#3170, the owner 2026-12-25: « le container
// au dessus du input … apparaît … alors qu'il ne devrait pas en mode vocal »).
//
//     at rest        ( Add a comment…              ) (💬→ 27)
//     held           ( ● 3″      ‹ Slide to cancel ) ( 🎙 )
//     locked     (🗑) ( [● 7″] ▁▂▅▇▅▃▂▁▃▆  ❚❚ ) ( ↑ )
//
// - HELD FROM THE BAR, the composer's field takes the bar's capsule as it does
//   for the keys (`takeOver`) and stays there. The mic stands where the item
//   after it stood (`LentField.neighbour`); with none, the field gives it the
//   room at its end.
// - LOCKED OR PAUSED, the take keeps the line and needs its controls: the bin
//   where the field began, its send where the mic stood.
// - NOTHING CHANGES UNTIL THE TAKE SHOWS: a hold too short, or refused the
//   microphone, never touches the bar.
// - OVER THE KEYS (a reply's hold) the field is where it was; the accessory row
//   goes with the microphone, and comes back after.
//
// The finger stays the bar's: its field hears it all along, under the composer
// (`relayVoiceHold`).
extension QuickComposer {
    /// The field's way to a take's place, the mic's own spring; and back.
    static var takeSpring: TimeInterval { MotionPace.springDuration(of: .element, .arriving, today: 0.42) }
    static var takeLeaves: TimeInterval { MotionPace.springDuration(of: .element, .leaving, today: 0.25) }
    /// When a kept take's field, on its way back, has left the place of the
    /// item after it (filmed: 0.1 s), sooner when it leaves sooner.
    static var takeClearsNeighbour: TimeInterval { 0.12 * takeLeaves / 0.25 }

    /// Room for the mic or the bin beside the field, and the gap.
    private static var bubbleRoom: CGFloat { CommentsInputBar.Metrics.controlSize + Spacing.sm }

    /// A take came into the field, was locked, or left it.
    func takeChanged() {
        guard isPresented else { return }
        guard isUpForHold, let heldField else { return showAccessoryRow() }
        // It leaves with the recorder's word (`voiceTakeEnded`).
        guard bar.voiceOverlay != nil else { return }
        if source == nil {
            takeOver(heldField)
            source?.neighbour?.isLent = true
            rider.isHidden = false
            // ⚠️ IN PLACE BEFORE THE MIC GROWS, which it does next: moved in the
            // same spring, its glyph slid into the circle from outside the
            // screen (filmed, a field alone in its bar).
            UIView.performWithoutAnimation {
                bar.showSurroundings(.ownBubble)
                standForTake()
                host.layoutIfNeeded()
            }
            return
        }
        // Locked, no finger holds it any more.
        let kept = bar.keepsTake
        if kept { measureCapsule() }
        animateTake(spring: Self.takeSpring) {
            if kept {
                self.bar.showSurroundings(.all)
                self.bar.dockField(height: self.restingCapsule.height)
                self.standAtRest()
            }
            self.standForTake()
        }
    }

    /// The take is over: the field back to the bar's capsule and words, then
    /// given back.
    func leaveTheTake(then done: @escaping () -> Void) {
        guard source != nil, host.window != nil, !MotionPreference.reducesMotion else { return done() }
        measureCapsule()
        if bar.docking.shown.contains(.ownBubble) {
            // Behind the mic, which leaves it there.
            source?.neighbour?.isLent = false
        } else {
            // A kept take's field still covers its place.
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.takeClearsNeighbour) { [weak self] in
                guard let self, isLeaving else { return }
                source?.neighbour?.isLent = false
            }
        }
        animateTake(spring: Self.takeLeaves, {
            self.bar.showSurroundings([])
            self.stand(inTheBar: true)
            self.standAtRest()
        }, then: done)
    }

    private func animateTake(
        spring duration: TimeInterval, _ change: @escaping () -> Void, then done: (() -> Void)? = nil
    ) {
        let laidOut = {
            change()
            self.host.layoutIfNeeded()
        }
        guard host.window != nil, !MotionPreference.reducesMotion else {
            UIView.performWithoutAnimation(laidOut)
            done?()
            return
        }
        UIView.animate(
            springDuration: duration, bounce: 0, options: [.allowUserInteraction, .beginFromCurrentState],
            animations: laidOut
        ) { _ in done?() }
    }

    /// At the bar's height as measured last. ⚠️ It was taken over under the
    /// finger, the bar's glass swollen, 1 pt lower than at rest: left there, the
    /// field landed too low and jumped as the bar's took over (the owner's
    /// recording, 2026-12-25).
    private func standAtRest() {
        rider.transform = CGAffineTransform(translationX: 0, y: -slack)
    }

    /// The field's edges for the take in it.
    private func standForTake() {
        let field = edges(of: restingCapsule)
        let row = source?.neighbour?.capsuleAtRest.map { edges(of: $0).trailing } ?? field.trailing
        if bar.keepsTake {
            stand(fieldAt: (field.leading + Self.bubbleRoom, row + Self.bubbleRoom))
        } else {
            stand(fieldAt: (field.leading, max(field.trailing, row + Self.bubbleRoom)))
        }
    }

    /// The accessory row round a field on the keys: away while a take is in it.
    func showAccessoryRow() {
        let shown = bar.docking.surrounds && wantsAccessoryRow
        guard shown != accessoryRow.isShown else { return }
        UIView.animate(
            withDuration: shown ? Self.surroundingsCome : Self.surroundingsGo, delay: 0,
            options: FieldDocking.ownPace.union(shown ? .curveEaseInOut : .curveEaseOut)
        ) { self.accessoryRow.setShown(shown) }
    }
}
