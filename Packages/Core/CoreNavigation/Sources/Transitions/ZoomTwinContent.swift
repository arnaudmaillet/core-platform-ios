import DesignSystem
import UIKit

/// A source's own look, live, as a hero's content when its words are laid
/// out at another width than the page's (#2988, epic #2983): a grid's tile of
/// words, a shelf's text card, a sound sheet's tile, the wallet's row. The
/// source builds the twin from its own component, at its own size, from the
/// live model, at every staging; the flight never lays it out again.
///
/// ⚠️ NEVER TWO TEXTS ON SCREEN AT ONCE (the owner, 2026-12-16). Its relation
/// is `.differentLayout`: the page's words are the flight's other operand
/// (`ZoomMixedEndsCard`, on the opening and on the close), so this twin fades
/// out over the first of an opening, the window's ground alone, then the
/// page's words come in — and the other way round on a close.
///
/// ⚠️ IT RIDES THE WINDOW, NEVER RE-LAID OUT (#255): scaled by the window's
/// width from its top-left corner, so its words keep their line breaks and
/// grow or shrink with the window. Posed from the flight's progress channel
/// (`setZoomContentBlend`), inside the window's own animation block, so it is
/// on the window's curve.
///
/// A live view, never a still: its emotes keep moving through the flight
/// (#2986, `FlightActivity.letPlayThrough`); the source lets its own cell
/// play through too, so the two take over from each other on one frame.
public final class ZoomTwinContent: UIView, ZoomFlightCard {
    /// The source's own view, at its resting size.
    public let twin: UIView
    private let restingSize: CGSize
    private let restingCornerRadius: CGFloat
    private let drawsWords: Bool
    private var isInWindow = false

    /// `twin` laid out at its resting size (its bounds); `cornerRadius` the
    /// source's own, what the window lands on. `drawsWords` false for a twin
    /// that is a picture of the post, not its words.
    public init(twin: UIView, cornerRadius: CGFloat, drawsWords: Bool = true) {
        self.twin = twin
        let size = twin.bounds.size
        restingSize = size.width > 0 && size.height > 0 ? size : CGSize(width: 96, height: 96)
        restingCornerRadius = cornerRadius
        self.drawsWords = drawsWords
        super.init(frame: CGRect(origin: .zero, size: restingSize))
        isUserInteractionEnabled = false
        // Its own window until it enters one.
        clipsToBounds = true
        layer.cornerRadius = cornerRadius
        layer.cornerCurve = .continuous
        twin.frame = bounds
        twin.isUserInteractionEnabled = false
        addSubview(twin)
        FlightActivity.letPlayThrough(self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - ZoomFlightContent

    public var zoomContentRelation: ZoomContentRelation { .differentLayout }
    public var zoomContentPlacesItself: Bool? { true }
    public var zoomContentDrawsWords: Bool? { drawsWords }

    /// Every pose: the window's width now, the twin scaled to it.
    public func setZoomContentBlend(_ t: CGFloat) {
        guard isInWindow, let window = superview?.bounds.size, window.width > 0 else { return }
        let scale = window.width / restingSize.width
        transform = CGAffineTransform(scaleX: scale, y: scale)
        center = .zero
    }

    /// In the window: placed by its top-left from here on, the window
    /// clipping it.
    public func zoomCardDidEnterPageWindow() {
        isInWindow = true
        clipsToBounds = false
        layer.cornerRadius = 0
        layer.anchorPoint = .zero
        setZoomContentBlend(1)
    }

    // MARK: - ZoomFlightWindow

    public var zoomRestingCornerRadius: CGFloat { restingCornerRadius }
    public var zoomRestingChrome: UIView? { nil }
    public func setZoomCornerRadius(_ radius: CGFloat) {}

    #if DEBUG
    /// The scale the twin rides at now. Tests.
    var debugScale: CGFloat { transform.a }
    #endif
}
