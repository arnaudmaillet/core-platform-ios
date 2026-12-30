import CoreModels
import CoreNavigation
import CoreStorage
import DesignSystem
import EmoteKit
import UIKit

// The viewer's reactions to a post (#3216, `PostReactions`), changed through the
// one like path: the ♥'s tap, and the reaction rail's draft.
//
// ❤️ is the post's like, so it moves the likes first, and only when it comes or
// goes: given three times it is one like. A like refused at once gives back the
// whole list, not ❤️ alone, with today's refusal.
extension StakeSession {
    /// The ♥'s tap: ❤️ on a post the viewer gave nothing, everything taken back
    /// on one they did, and the same reactions put back by the tap after.
    func tapReactions(on post: PostID, from source: UIResponder, lands: @escaping @MainActor () -> Bool) {
        let isOn: @MainActor () -> Bool = { [weak self] in (self?.total(on: post) ?? 0) > 0 }
        MemberGates.toggle(.like, from: source, isOn: isOn, flip: { [weak self, weak source] in
            guard let self, let source, lands(), let reactions else { return }
            let before = reactions.given(on: post)
            let last = takenBack[post].flatMap { $0.viewer == reactions.viewer ? $0.given : nil }
            let next = before.isEmpty ? last ?? .heart : .none
            guard give(next, on: post, from: source) else { return }
            takenBack[post] = next.isEmpty ? (before, reactions.viewer) : nil
            Haptics.play(next.isEmpty ? .takeBack : .commit)
            if next.isHeartAlone { receiptControl(on: post.rawValue, preferring: source)?.playLike() }
        })
    }

    /// The rail opened on `post`, or a tap on it changed what it holds: every
    /// surface shows it, nothing is sent (`sendReactions`).
    public func draftReactions(_ given: ViewerReactions, on post: PostID) {
        reactions?.draft(given, on: post)
    }

    /// The rail closed: its draft is what the viewer gives `post`, sent once,
    /// and only when it changed something. Nothing with no draft.
    public func sendReactions(on post: PostID, from source: UIResponder) {
        guard let reactions, let draft = reactions.draft(on: post) else { return }
        guard draft != reactions.settled(on: post) else { return reactions.dropDraft(on: post) }
        if give(draft, on: post, from: source) { takenBack[post] = nil }
    }

    /// `given` in the place of what the viewer had: the like first, then the
    /// emotes. False when the like was refused: nothing moved, and the refusal
    /// is on screen.
    private func give(_ given: ViewerReactions, on post: PostID, from source: UIResponder) -> Bool {
        guard let reactions else { return false }
        let before = reactions.settled(on: post)
        // The total to come, before the like moves the count under it.
        reactions.draft(given, on: post, quietly: true)
        if given.hasHeart != before.hasHeart, !moveLike(given: given.hasHeart, on: post.rawValue, from: source) {
            reactions.dropDraft(on: post)
            return false
        }
        // Tells every surface (`PostReactions.changes`), this one included.
        reactions.send(given, over: before, on: post)
        log("reactions post=\(post.rawValue) given=\(given.given) before=\(before.given)")
        return true
    }

    /// The viewer's like on `key`, given or taken back. False when refused.
    private func moveLike(given: Bool, on key: String, from source: UIResponder) -> Bool {
        if given {
            switch movingWallet({ wallet.stake(.likes(WalletStore.Policy.defaultStakeAmount), on: key) }) {
            case .boosted(_, _, let spent):
                // Sent when the surface ends (`end`), or by the outbox.
                let burst = liveBurst(on: key) ?? openBurst(on: key)
                burst.staked += spent
                burst.undoable += spent
                return true
            case .targetCapReached:
                return true
            case .unavailable:
                refuseUnsavable(on: receiptControl(on: key, preferring: source), from: source)
            case .insufficientBalance, .noShotsLeft, .shotDoesNotFit:
                refuse(on: key, from: source)
            }
        } else {
            switch takeBackHeldLike(on: key) {
            case .takenBack, .nothingHeld:
                dropBurst(on: key)
                return true
            case .unavailable:
                refuseUnsavable(on: receiptControl(on: key, preferring: source), from: source)
            case .final:
                refuse(on: key, from: source)
            }
        }
        return false
    }

    private func refuse(on key: String, from source: UIResponder) {
        Haptics.play(.error)
        receiptControl(on: key, preferring: source)?.playStakeRefusal()
    }
}
