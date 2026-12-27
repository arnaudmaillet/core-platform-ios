import UIKit

/// The amounts a long press on a STAKE control offers — the feed rail's
/// boost button and every card's like chip, one menu, so the two doors to the
/// same spend can never offer different things.
///
/// No entry on the post pages' ♥ since #3076 (their long press is free);
/// the lists' like chips, the "…" menus and the column's pill still raise it.
///
/// Built from plain numbers rather than from the wallet: DesignSystem sits
/// below the store, and the hosts that own one (Feed, Profile) push its
/// answer in.
@MainActor
public enum StakeMenu {
    /// What the menu is built from, at the moment it is raised.
    public struct State: Equatable, Sendable {
        /// Points the viewer can spend.
        public var balance: Int
        /// What the viewer has ALREADY staked on this post.
        public var stakedOnTarget: Int
        /// What this surface can still take back (its session's spend).
        public var undoable: Int
        /// The most one viewer can stake on one post.
        public var perTargetCap: Int
        /// What a plain tap spends — the default amount, and the menu's only
        /// plain amount.
        public var tapAmount: Int
        /// Shots left in the viewer's ×100 cartridge pack; 0 = no pack.
        public var shotsLeft: Int
        /// What ONE shot stakes.
        public var shotAmount: Int
        /// A like costs a point. False while the economy is paused (#3095):
        /// a control says "Like", raises no menu and names no stake.
        public var chargesLikes: Bool

        public init(
            balance: Int, stakedOnTarget: Int, undoable: Int,
            perTargetCap: Int, tapAmount: Int, shotsLeft: Int, shotAmount: Int, chargesLikes: Bool = true
        ) {
            self.balance = balance
            self.stakedOnTarget = stakedOnTarget
            self.undoable = undoable
            self.perTargetCap = perTargetCap
            self.tapAmount = tapAmount
            self.shotsLeft = shotsLeft
            self.shotAmount = shotAmount
            self.chargesLikes = chargesLikes
        }

        /// Room left under the per-post cap.
        public var remaining: Int { max(0, perTargetCap - stakedOnTarget) }

        /// Whether a plain tap can spend anything: near the cap it costs only
        /// the remainder (the store clamps), so that is what is judged.
        public var canTap: Bool {
            let cost = min(tapAmount, remaining)
            return remaining > 0 && balance >= cost
        }

        /// Whether a shot can fire its WHOLE amount: a loaded pack, the
        /// points, and room for all of them on this post. A shot the cap
        /// would clamp is not offered — a pack's shot is worth its number,
        /// and the wallet refuses one that does not fit whole the same way
        /// (`WalletBoostOutcome.shotDoesNotFit`).
        public var canShoot: Bool {
            shotsLeft > 0 && balance >= shotAmount && remaining >= shotAmount
        }
    }

    public nonisolated static let title = "Stake on this post"

    /// The menu, top to bottom: the ×100 SHOT (loaded: "×100 — N left"; no
    /// pack: "Get ×100 cartridges in the Shop", which OPENS the Shop on its
    /// Boosts through `openShop`), the default amount, and Undo while the
    /// surface holds a spend to take back.
    ///
    /// ⚠️ **NO MULTI-POINT AMOUNT IS FREE.** Staking several points in one
    /// gesture is what the shop's ×100 cartridge pack sells (2026-10-02): the
    /// menu used to offer Max and 100 to everyone, and now offers only the
    /// default amount unless a pack is loaded. Unavailable entries are drawn
    /// DISABLED rather than left out, with a subtitle saying why, so the menu
    /// always says what exists and how to get it. The one exception is the
    /// empty pack's row: it is the way TO the pack, so with an `openShop` it
    /// is enabled and opens the Shop (2026-10-02) — without one (no shop
    /// sells packs: the fleet, a test host) it stays a disabled signpost.
    ///
    /// `showsStake` heads the menu with what the viewer has already staked
    /// on the post ("You staked 37 points", #668), while there is any. OFF by
    /// default: only the snap feed's controls ask for it — its like button
    /// stopped showing the viewer's spend as a number, and the menu is where
    /// that answer went. The cards' like chips never showed it and don't.
    ///
    /// `showsBalance` heads it, above everything, with what the viewer can
    /// still spend ("250 likes left", #2651): the screen that asks has no
    /// balance in its bars any more, and #2336 keeps the balance where likes
    /// are spent. A row that reads, disabled. An unknown balance (`Int.max`,
    /// an unwired host) draws none.
    public static func elements(
        for state: State,
        stake: @escaping @MainActor (Int) -> Void,
        shoot: @escaping @MainActor () -> Void,
        undo: (@MainActor () -> Void)?,
        openShop: (@MainActor () -> Void)? = nil,
        showsStake: Bool = false,
        showsBalance: Bool = false
    ) -> [UIMenuElement] {
        var actions: [UIMenuElement] = []
        if showsBalance, state.balance != .max {
            actions.append(UIAction(
                title: balanceLine(state.balance),
                image: UIImage.symbol(named: LikesSymbol.glyph),
                attributes: .disabled
            ) { _ in })
        }
        if showsStake, state.stakedOnTarget > 0 {
            // A row that reads, not one that acts: disabled.
            actions.append(UIAction(
                title: stakedLine(state.stakedOnTarget),
                image: UIImage.symbol(named: LikesSymbol.glyph),
                attributes: .disabled
            ) { _ in })
        }
        actions.append(shotAction(for: state, shoot: shoot, openShop: openShop))

        let tap = UIAction(
            title: likes(state.tapAmount),
            image: UIImage.symbol(named: LikesSymbol.glyph)
        ) { _ in stake(state.tapAmount) }
        if !state.canTap { tap.attributes = .disabled }
        actions.append(tap)

        if state.undoable > 0, let undo {
            actions.append(UIAction(
                title: "Undo stakes (\(state.undoable))",
                image: AppSymbol.undo.image(role: .control),
                attributes: .destructive
            ) { _ in undo() })
        }
        return actions
    }

    /// The pack's name, after what one shot stakes: "×100". The shop's row
    /// and the menu's entry both read it.
    public nonisolated static func shotName(_ shotAmount: Int) -> String { "×\(shotAmount)" }

    /// The shot glyph — the menu's entry and the shop's row: the owner's
    /// bolt, filled, the shot's mark (#2956).
    public nonisolated static let shotGlyph = AppSymbol.bolt.name(role: .mark)

    /// "×100 — 2 left" with a pack. Without one, "×100 · Get ×100 cartridges
    /// in the Shop": the Shop's door when there is one, disabled when not.
    private static func shotAction(
        for state: State, shoot: @escaping @MainActor () -> Void, openShop: (@MainActor () -> Void)?
    ) -> UIAction {
        let name = shotName(state.shotAmount)
        guard state.shotsLeft > 0 else {
            let action = UIAction(title: name, image: UIImage.symbol(named: shotGlyph)) { _ in openShop?() }
            action.subtitle = shopSubtitle(state.shotAmount)
            if openShop == nil { action.attributes = .disabled }
            return action
        }
        let action = UIAction(
            title: "\(name) — \(state.shotsLeft) left",
            image: UIImage.symbol(named: shotGlyph)
        ) { _ in shoot() }
        if state.remaining < state.shotAmount {
            action.subtitle = state.remaining == 0
                ? "This post holds all it can take"
                : "Only \(likes(state.remaining)) more fit on this post"
        } else if state.balance < state.shotAmount {
            action.subtitle = "Not enough likes"
        } else {
            action.subtitle = "\(likes(state.shotAmount)) in one tap"
        }
        if !state.canShoot { action.attributes = .disabled }
        return action
    }

    /// "Get ×100 cartridges in the Shop" — the empty pack's row.
    public nonisolated static func shopSubtitle(_ shotAmount: Int) -> String {
        "Get \(shotName(shotAmount)) cartridges in the Shop"
    }

    /// "250 likes left" — what the viewer can still spend (#2651).
    public nonisolated static func balanceLine(_ balance: Int) -> String {
        "\(likes(max(0, balance))) left"
    }

    /// "You staked 37 likes" — the viewer's total on the post (#668).
    public nonisolated static func stakedLine(_ amount: Int) -> String {
        "You staked \(likes(amount))"
    }

    /// "1 like", "100 likes" — currency A's amount, as people read it
    /// (the owner, 2026-10-18: likes and gems).
    public nonisolated static func likes(_ amount: Int) -> String {
        amount == 1 ? "1 like" : "\(amount) likes"
    }

    // MARK: - The undo toast (#957)

    /// "Staked 15 likes" — the burst so far on one post.
    public nonisolated static func stakedToastMessage(_ amount: Int) -> String {
        "Staked \(likes(amount))"
    }

    /// One burst's toasts (#1375): every tap updates the burst's toast in
    /// place, and an update settles the toast before it — whose commit must
    /// then do nothing, the burst going on. `next()` numbers each toast; a
    /// toast's commit asks `isCurrent` first. A class, so a toast's commit
    /// can still ask once the surface that staked is gone.
    @MainActor
    public final class Burst {
        public private(set) var generation = 0
        public init() {}
        /// Numbers the toast about to show.
        public func next() -> Int {
            generation += 1
            return generation
        }
        /// Whether `generation` is still the burst's latest toast.
        public func isCurrent(_ generation: Int) -> Bool { generation == self.generation }
    }

    /// The toast a stake shows (#957), with Undo for the WHOLE burst: every
    /// tap on the same post updates the one toast in place (its id) — the
    /// amount, and the countdown restarted — rather than stacking one per
    /// tap; one per surface, whose tally it shows.
    ///
    /// ⚠️ THE TOAST IS THE UNDO WINDOW (#1375, the owner 2026-10-18). It
    /// follows the screen on top through a push or a pop (`ToastOverlay`),
    /// its Undo working until its countdown ends —
    /// and `commit` runs when it ends without an undo (time, a swipe, the
    /// background, another undoable toast): that is when the burst is sent.
    /// Leaving the screen that staked no longer closes it. A caller numbers
    /// its toasts with a `Burst` so an in-place update does not commit.
    /// No haptic of its own: each tap already played one.
    @discardableResult
    public static func undoToast(
        staked amount: Int,
        on targetID: String,
        from source: UIViewController,
        commit: @escaping @MainActor () -> Void = {},
        undo: @escaping @MainActor () -> Void
    ) -> ToastView {
        Feedback.undoable(
            stakedToastMessage(amount), symbol: LikesSymbol.glyph, from: source,
            // Per surface too: each keeps its own tally, and a burst on the
            // same post from another surface is its own toast (the one undo
            // slot settles the other).
            id: "stake-\(ObjectIdentifier(source).hashValue)-\(targetID)",
            playsHaptic: false, commit: commit, undo: undo
        )
    }

    /// Closes a stake's undo toast: the burst can no longer be taken back
    /// (the surface moved on, or the menu's Undo already did it).
    public static func closeUndoToast(_ toast: ToastView?) {
        guard let toast, !toast.isDismissing else { return }
        toast.dismiss(animated: true)
    }

    /// The whole menu, titled.
    public static func menu(
        for state: State,
        stake: @escaping @MainActor (Int) -> Void,
        shoot: @escaping @MainActor () -> Void,
        undo: (@MainActor () -> Void)?,
        openShop: (@MainActor () -> Void)? = nil
    ) -> UIMenu {
        UIMenu(
            title: title,
            children: elements(for: state, stake: stake, shoot: shoot, undo: undo, openShop: openShop)
        )
    }
}
