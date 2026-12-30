import DesignSystem
import UIKit

/// What the page tells the rail it opens (#3215).
public extension ReactionRailOverlay {
    /// The page's ♥ with its count, for the bubble to come out of and go back into
    /// (`ReactionPopoverHeart`).
    struct PageHeart {
        /// Where it is now, in the window's space.
        public let frame: @MainActor () -> CGRect
        /// How it looks now, even hidden.
        public let picture: @MainActor () -> UIImage?
        /// Hides the page's own meanwhile (0) and gives it back (1).
        public let show: @MainActor (_ opacity: CGFloat) -> Void
        /// Puts a picture of it over its place, in the page: it scrolls with it.
        let place: @MainActor (_ picture: UIView) -> Void

        /// The part `rect` of `view`, whose ♥ `show` hides.
        public init(
            in view: UIView, rect: @escaping @MainActor () -> CGRect,
            show: @escaping @MainActor (_ opacity: CGFloat) -> Void
        ) {
            frame = { [weak view] in view?.convert(rect(), to: nil) ?? .zero }
            picture = { [weak view] in
                guard let view else { return nil }
                let part = rect()
                // Shown for the drawing alone: nothing reaches the screen between.
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                show(1)
                // UIKit greys the page's tints while the bubble is up: not the ♥'s.
                // ⚠️ `.automatic` after it, never what it read: that is the page's
                // mode of the moment, and the ♥ would keep it.
                view.tintAdjustmentMode = .normal
                view.layoutIfNeeded()
                let image = UIGraphicsImageRenderer(size: part.size).image { context in
                    context.cgContext.translateBy(x: -part.minX, y: -part.minY)
                    view.layer.render(in: context.cgContext)
                }
                view.tintAdjustmentMode = .automatic
                show(0)
                CATransaction.commit()
                return image
            }
            self.show = show
            place = { [weak view] picture in
                guard let view, let line = view.superview else { return }
                picture.frame = view.convert(rect(), to: line)
                line.addSubview(picture)
            }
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
        /// Dims what else the post draws on its page (#3216), for a rail over a
        /// picture: told how much of it shows, 1 whole. Nil: nothing dims.
        public let dimming: (@MainActor (_ opacity: CGFloat) -> Void)?
        /// The page's ♥, which the bubble takes in and gives back.
        public let heart: PageHeart?

        public init(
            view: UIView, finger: UIGestureRecognizer? = nil, row: CGRect? = nil, room: CGRect? = nil,
            yielding: [UIView] = [], covered: UIView? = nil,
            dimming: (@MainActor (_ opacity: CGFloat) -> Void)? = nil, heart: PageHeart? = nil
        ) {
            self.view = view
            self.finger = finger
            self.row = row
            self.room = room
            self.yielding = yielding
            self.covered = covered
            self.dimming = dimming
            self.heart = heart
        }
    }
}
