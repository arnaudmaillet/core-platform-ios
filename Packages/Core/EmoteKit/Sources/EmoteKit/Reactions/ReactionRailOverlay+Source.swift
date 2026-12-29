import DesignSystem
import UIKit

/// What the page tells the rail it opens (#3215).
public extension ReactionRailOverlay {
    /// The page's ♥ and count for a library that carries them down.
    struct PageControl {
        /// A second one of the page's button, which the page keeps at the
        /// same content (symbol, count, like) for as long as it lives: it
        /// leaves the row and comes back without a change.
        public let twin: AppIconButton
        /// Hides the page's own meanwhile (0) and gives it back (1).
        public let show: @MainActor (_ opacity: CGFloat) -> Void

        public init(twin: AppIconButton, show: @escaping @MainActor (_ opacity: CGFloat) -> Void) {
            self.twin = twin
            self.show = show
        }
    }

    /// What was pressed, and what the page says around it.
    struct Source {
        /// The pressed control: the overlay takes its look.
        public let view: UIView
        /// The press's own recogniser, still down: its finger may carry on
        /// into the library (#3078). It can pick nothing: its touch is the
        /// control's for as long as it lasts.
        public let finger: UIGestureRecognizer?
        /// The pressed glyph, in `view`'s space.
        public let glyph: CGRect
        /// The row the rail stands over, in the window's space; the control's
        /// own when nil.
        public let row: CGRect?
        /// The page's free room (the window's space), from its top bar to
        /// what stays under the rail; the safe area when nil.
        public let room: CGRect?
        /// The page's own views the rail covers, faded while it is up.
        public let yielding: [UIView]
        /// The page's text the rail stands on: only the band right under the
        /// rail fades, the lines over it stay.
        public let covered: UIView?
        /// The page's own button, for a library that carries it down.
        public let carrying: PageControl?

        public init(
            view: UIView, finger: UIGestureRecognizer? = nil, glyph: CGRect? = nil, row: CGRect? = nil,
            room: CGRect? = nil, yielding: [UIView] = [], covered: UIView? = nil, carrying: PageControl? = nil
        ) {
            self.view = view
            self.finger = finger
            self.glyph = glyph ?? view.bounds
            self.row = row
            self.room = room
            self.yielding = yielding
            self.covered = covered
            self.carrying = carrying
        }
    }
}
