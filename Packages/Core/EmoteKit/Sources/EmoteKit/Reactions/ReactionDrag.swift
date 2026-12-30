import CoreGraphics

/// The vertical drag between the rail and the library (#3088, #3215): the bubble's
/// growing edge under the finger, both ways. Pure, so the tests read it without
/// one.
///
/// Everything here is counted in the direction the library opens
/// (`RailPlacement.Direction`): a travel is positive toward it, whichever way
/// that is on the screen.
///
/// | The finger | Here |
/// |---|---|
/// | let go, from the rail | the library past a quarter of the way, or flicked open |
/// | let go, from the library | the rail under half way, or flicked back |
/// | on past the rail, toward the post | iOS's own closing, `closesPast` points on |
struct ReactionDrag: Equatable, Sendable {
    /// The share past which a release opens the library, from the rail.
    static let opensPast: CGFloat = 0.25
    /// How far past the rail the finger closes it.
    static let closesPast: CGFloat = 32
    /// A flick decides whatever the share, from this speed (points a second)…
    static let flickVelocity: CGFloat = 600
    /// …once the finger has travelled this far, so a wobble decides nothing.
    static let flickMinimumTravel: CGFloat = 10

    /// From the rail to the library; 0 for no library to open.
    let panelTravel: CGFloat
    /// The library's share the drag caught.
    let start: CGFloat

    /// The library's share once the finger has gone `travel`.
    func share(at travel: CGFloat) -> CGFloat {
        guard panelTravel > 0 else { return 0 }
        return min(max(start + travel / panelTravel, 0), 1)
    }

    /// Whether the finger is far enough past the rail to close it.
    func closes(at travel: CGFloat) -> Bool { start * panelTravel + travel <= -Self.closesPast }

    /// Whether a release there, at `velocity` points a second, goes to the library.
    func opens(at travel: CGFloat, velocity: CGFloat) -> Bool {
        if abs(travel) >= Self.flickMinimumTravel, abs(velocity) >= Self.flickVelocity { return velocity > 0 }
        return share(at: travel) >= (start < 0.5 ? Self.opensPast : 0.5)
    }

    /// The finger's `velocity` as the share's.
    func shareVelocity(_ velocity: CGFloat) -> CGFloat { velocity / max(1, panelTravel) }
}
