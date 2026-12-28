import UIKit

/// A full-width picture melting into the page it lies on (#3210): the banner
/// of a profile and of a place.
///
/// ```
///   ┌──────────────────────────┐
///   │                          │  the picture, bare
///   │ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─│ start: 0
///   │       ~~ picture ~~      │  climbs early…
///   │ (◯)  Name                │  63 % at the type's top
///   │      41   12   3.5K      │  …then slower and slower
///   └                          ┘ foot: the page, with no edge to see
/// ```
///
/// ⚠️ **IT SLOWS DOWN INTO THE PAGE.** A fade that is steepest at its very end
/// stops dead on the page: the eye sees a brighter line where it does (Mach
/// bands), and on a white page it reads as a halo. This one is long and lands
/// flat.
///
/// Pure arithmetic: `PageFadeView` draws it. Every height is in the
/// coordinates of whoever asks.
public enum PageFade {
    /// The page's opacity `t` of the way from the start (0) to the foot (1).
    public static func opacity(at t: CGFloat) -> CGFloat {
        let t = max(0, min(t, 1))
        return 1 - pow(1 - pow(t, rise), landing)
    }

    /// Where the page is `opacity` whole: `opacity(at:)`, the other way.
    public static func progress(atOpacity opacity: CGFloat) -> CGFloat {
        let opacity = max(0, min(opacity, 1))
        return pow(1 - pow(1 - opacity, 1 / landing), 1 / rise)
    }

    /// How softly it leaves the picture, and how flat it lands on the page.
    static let rise: CGFloat = 1.5
    static let landing: CGFloat = 2.2

    /// Where a fade runs: clear above `start`, the page from `foot` down.
    public struct Span: Equatable, Sendable {
        public var start: CGFloat
        public var foot: CGFloat

        public init(start: CGFloat, foot: CGFloat) {
            self.start = start
            self.foot = foot
        }

        /// The page's opacity at the height `y`.
        public func opacity(at y: CGFloat) -> CGFloat {
            guard foot > start else { return y >= foot ? 1 : 0 }
            return PageFade.opacity(at: (y - start) / (foot - start))
        }

        /// The height at which the page is `opacity` whole.
        public func height(atOpacity opacity: CGFloat) -> CGFloat {
            start + PageFade.progress(atOpacity: opacity) * (foot - start)
        }
    }

    // MARK: - Under type

    /// The page behind the type's top at rest: on a 440 × 956 pt screen the
    /// fade starts 130 pt from the top (the owner, 2026-12-28).
    public static let restingOpacityAtType: CGFloat = 0.63
    /// ⚠️ NEVER LESS THAN THIS BEHIND THE TYPE'S TOP, whatever the screen,
    /// the text size or the scroll: it keeps the page's ink at 4.5:1 or more
    /// over the worst picture (white on a black page: 4.58).
    public static let leastOpacityAtType: CGFloat = 0.54
    /// How much of a climb the start follows on screen: the picture loses
    /// height by its foot, and gives the fade some of what is above.
    static let climbShare: CGFloat = 0.75

    /// Where the fade starts for the page to be `opacity` whole at `typeTop`.
    static func start(typeTop: CGFloat, foot: CGFloat, opacity: CGFloat) -> CGFloat {
        let t = progress(atOpacity: opacity)
        guard t < 1 else { return typeTop }
        return (typeTop - t * foot) / (1 - t)
    }

    /// The fade under type whose top is `typeTop`, on a picture whose foot is
    /// `foot`, both moving with the page: a pull down takes the whole fade
    /// along; a climb of `climbed` points moves its start by `climbShare` of
    /// it only.
    public static func span(typeTop: CGFloat, foot: CGFloat, climbed: CGFloat = 0) -> Span {
        let resting = max(0, start(typeTop: typeTop, foot: foot, opacity: restingOpacityAtType))
        let climbing = resting + max(0, climbed) * (1 - climbShare)
        return Span(start: min(climbing, start(typeTop: typeTop, foot: foot, opacity: leastOpacityAtType)), foot: foot)
    }
}

/// Draws a `PageFade` over a picture, in the page's tone. Pin it over the
/// picture and hand it the `span` in its own coordinates at rest.
///
/// ⚠️ ONE GRADIENT, ITS COLOURS NEVER TOUCHED BY A SCROLL. A climb moves the
/// span on every frame: only the layer's frame follows, its stops being
/// fractions of the span. No mask, no blur, no offscreen pass, and nothing
/// built per frame.
public final class PageFadeView: UIView {
    /// Where the fade runs. Nil draws nothing.
    public var span: PageFade.Span? {
        didSet { if span != oldValue { place() } }
    }

    /// How far the view's top stands above where it rests, as
    /// `HeroBannerPictureView.stretch`: the span is measured from the resting top.
    public var stretch: CGFloat = 0 {
        didSet { if stretch != oldValue { place() } }
    }

    /// The tone it lands on: the page's.
    public var tone: UIColor = Surface.page {
        didSet { if tone != oldValue { paint() } }
    }

    private let gradient = CAGradientLayer()

    /// The curve is drawn as this many straight pieces: under 0.1 % off it.
    static let pieces = 48
    /// The gradient runs on, whole, this far past the foot: a foot between
    /// two pixels would else show a thread of the picture.
    static let overrun: CGFloat = 2

    override public init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        gradient.locations = (0...Self.pieces).map { NSNumber(value: Double($0) / Double(Self.pieces)) }
        gradient.startPoint = CGPoint(x: 0.5, y: 0)
        gradient.isHidden = true
        layer.addSublayer(gradient)
        paint()
        // A CGColor does not follow the appearance.
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitUserInterfaceLevel.self]) { (self: PageFadeView, _) in
            self.paint()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override public func layoutSubviews() {
        super.layoutSubviews()
        place()
    }

    private func paint() {
        let tone = tone.resolvedColor(with: traitCollection)
        withoutAnimation {
            gradient.colors = (0...Self.pieces).map { piece in
                tone.withAlphaComponent(PageFade.opacity(at: CGFloat(piece) / CGFloat(Self.pieces))).cgColor
            }
        }
    }

    private func place() {
        HeroBannerCost.measure(.fade) { placeGradient() }
    }

    private func placeGradient() {
        withoutAnimation {
            guard let span, span.foot > span.start, bounds.width > 0 else {
                gradient.isHidden = true
                return
            }
            let height = span.foot - span.start + Self.overrun
            gradient.isHidden = false
            gradient.frame = CGRect(x: 0, y: stretch + span.start, width: bounds.width, height: height)
            gradient.endPoint = CGPoint(x: 0.5, y: (height - Self.overrun) / height)
        }
    }

    private func withoutAnimation(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    #if DEBUG
    /// Where the gradient is drawn, in this view's current space.
    public var debugFadeFrame: CGRect { gradient.isHidden ? .zero : gradient.frame }
    public var debugOpacities: [CGFloat] { (gradient.colors as? [CGColor] ?? []).map(\.alpha) }
    #endif
}
