import CoreModels
import DesignSystem
import UIKit

/// Whoever holds the app's `MemberGating`, found up the responder chain.
///
/// Adopted by the shell's tab bar controller. A control drawn deep inside a
/// screen — a card's like chip, a rail button, a comment field — finds the
/// gate from itself, without a dependency threaded through every screen that
/// draws it (`firstController(as:)`: its view controllers, then from a sheet
/// its presenter and the presenter's children, #2565). The same shape as
/// `StakeShopOpening`.
@MainActor
public protocol MemberGateProviding: AnyObject {
    var memberGate: any MemberGating { get }
}

@MainActor
public enum MemberGates {
    /// The gate up `source`'s responder chain, or nil off-screen (a control not
    /// in a window has no chain to the shell).
    public static func gate(from source: UIResponder) -> (any MemberGating)? {
        source.firstController(as: (any MemberGateProviding).self)?.memberGate
    }

    /// Whether the viewer up `source`'s chain is a GUEST: a gate found, and
    /// it says not a member. Off-screen, or outside the shell, this is false
    /// (nothing is gated), as `perform` reads it.
    public static func isGuest(_ source: UIResponder) -> Bool {
        gate(from: source)?.isMember == false
    }

    /// `requireMember` from `source`. With no gate up the chain the answer is
    /// yes: outside the shell (tests, previews) nothing is gated, and the write
    /// is still refused server-side for a guest.
    public static func requireMember(for action: GatedAction, from source: UIResponder) async -> Bool {
        guard let gate = gate(from: source) else { return true }
        return await gate.requireMember(for: action)
    }

    /// Runs `body` if the viewer may make this write — what a control's
    /// handler calls.
    ///
    /// **Synchronous for a member** (and with no gate up the chain): the
    /// optimistic glyph, the haptic and the stake theatre land in the same
    /// turn as the tap, exactly as before the gate existed. Only a guest goes
    /// through the sheet, and `body` then runs after they sign up — the action
    /// they started — or never, if they close it.
    public static func perform(
        _ action: GatedAction,
        from source: UIResponder,
        _ body: @escaping @MainActor () -> Void
    ) {
        guard let gate = gate(from: source), !gate.isMember else {
            body()
            return
        }
        Task { @MainActor in
            if await gate.requireMember(for: action) { body() }
        }
    }

    /// `perform` for a control that turns something on and off (a like, a
    /// save). A member's tap flips it. A guest's tap meant ON, whatever the
    /// account they then sign in to already holds: it never takes back a like
    /// or a save made before. `then` runs in both cases: the control may have
    /// to be redrawn as the account has it.
    public static func toggle(
        _ action: GatedAction,
        from source: UIResponder,
        isOn: @escaping @MainActor () -> Bool,
        flip: @escaping @MainActor () -> Void,
        then: @escaping @MainActor () -> Void = {}
    ) {
        let wasGuest = isGuest(source)
        perform(action, from: source) {
            if !(wasGuest && isOn()) { flip() }
            then()
        }
    }
}
