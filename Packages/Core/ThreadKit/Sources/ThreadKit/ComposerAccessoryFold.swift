/// THE FOLD RULE of the quick composer's accessory row (#2913, the owner
/// 2026-12-13): the reaction rail (and "View comments" with it) over the
/// field while the draft is empty or on one line; from the draft's second
/// line, folded into one small reaction bubble above the emote capsule.
///
/// - **Folds on line 2** and **stays folded for that draft** until it is
///   sent or the field is emptied — deleting a word right at a line break
///   must not make it blink.
/// - **A tap on the bubble** brings the rail back to its one-line place for
///   a moment (`isPeeking`) while the field drops to one line, its last.
/// - **A reaction, a tap anywhere else or a typed character** folds it back,
///   and the field grows back.
///
/// Pure, for tests: the composer feeds it and draws what it says.
public struct ComposerAccessoryFold: Equatable, Sendable {
    /// The accessory row is the bubble.
    public private(set) var isFolded = false
    /// Folded, the rail out over a one-line field for a moment.
    public private(set) var isPeeking = false

    public init() {}

    /// What the row shows now.
    public enum Shape: Equatable, Sendable {
        /// The row above the field: empty or one line, or a peek.
        case row
        /// The bubble, the field at its draft's height.
        case bubble
    }

    public var shape: Shape { isFolded && !isPeeking ? .bubble : .row }

    /// Whether the field is held on one line: while the rail peeks.
    public var holdsFieldOnOneLine: Bool { isFolded && isPeeking }

    /// The draft changed — typed, deleted, pasted, set: `lines` it takes now.
    /// Any change ends a peek (a typed character folds the rail back).
    public mutating func draftChanged(lines: Int) {
        isPeeking = false
        if lines == 0 {
            isFolded = false
        } else if lines >= 2 {
            isFolded = true
        }
    }

    /// The draft went: sent, or the composer is up for another target.
    public mutating func reset() {
        isFolded = false
        isPeeking = false
    }

    /// A tap on the bubble: the rail back in its one-line place.
    public mutating func tapBubble() {
        guard isFolded else { return }
        isPeeking = true
    }

    /// A reaction, or a tap anywhere else: back into the bubble.
    public mutating func foldBack() {
        isPeeking = false
    }
}
