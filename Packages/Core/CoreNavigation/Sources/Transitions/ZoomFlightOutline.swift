import ObjectiveC
import UIKit

/// The outline a hero rests on when its source is not a rounded rectangle
/// (#2949): a map face is the app's tile, a super-ellipse across its whole
/// short side (|x|ⁿ + |y|ⁿ = 1, n = 2.6 on the classic face, tighter on a
/// big one), run straight along its long side on a 4:5 face. A layer's
/// corner cannot draw it (`PLATFORM_TRAPS`: no corner curve draws a squircle
/// between an app icon and a disc), so a flight that only swept its corner
/// flew a plain rounded rectangle and swapped to the tile at the landing's
/// last frame — the jump the owner filmed.
///
/// ⚠️ ONE HERO API: the source's card states it (`ZoomFlightCard
/// .zoomRestingOutline`), the flight tends to it (`ZoomFlightOutline`), and a
/// card that states none — the feed's, the profile's, the row's stories' —
/// flies exactly as before, on its corner alone.
public struct ZoomRestingOutline: Equatable, Sendable {
    /// The corners' super-ellipse exponent at rest: 2 a circular arc.
    public let exponent: CGFloat

    public init(exponent: CGFloat) {
        self.exponent = max(exponent, 2)
    }

    /// Where a flight stands between the source (0) and the page (1), read
    /// off the corner the drivers sweep: every driver — the springs, the
    /// grab, the catch, the landing — already moves the corner in step with
    /// the card's size, so the outline follows each of them with no pose of
    /// its own. Exactly 0 on the resting corner. Pure.
    nonisolated static func progress(corner: CGFloat, resting: CGFloat, page: CGFloat) -> CGFloat {
        let span = page - resting
        guard abs(span) >= 0.5 else { return corner > resting + 0.25 ? 1 : 0 }
        return min(max((corner - resting) / span, 0), 1)
    }

    /// The outline at `progress` for a card of `size` whose corner is
    /// `corner` now: the tile across the whole short side and this exponent
    /// at the source; the card's own corner as a circular arc at the page.
    /// In between, both tend together. Pure.
    nonisolated func pose(progress: CGFloat, size: CGSize, corner: CGFloat) -> (radius: CGFloat, exponent: CGFloat) {
        let p = min(max(progress, 0), 1)
        let short = max(min(size.width, size.height) / 2, 0)
        let radius = min((1 - p) * short + p * max(corner, 0), short)
        return (radius, exponent + (2 - exponent) * p)
    }

    /// A rectangle of `size` whose four corners are quarter super-ellipses of
    /// `radius` and `exponent`: the map face's outline at the source end
    /// (`MapFaceShape.outlineDistance`'s), a circular-cornered rectangle at
    /// 2. Pure.
    public nonisolated static func path(
        size: CGSize, radius: CGFloat, exponent: CGFloat, segments: Int = 24
    ) -> CGPath {
        let path = CGMutablePath()
        let width = max(size.width, 0), height = max(size.height, 0)
        let r = min(max(radius, 0), width / 2, height / 2)
        guard r > 0.01 else {
            path.addRect(CGRect(x: 0, y: 0, width: width, height: height))
            return path
        }
        // Each corner's centre, and the quadrant it bulges toward.
        let corners: [(centre: CGPoint, sx: CGFloat, sy: CGFloat)] = [
            (CGPoint(x: width - r, y: height - r), 1, 1),
            (CGPoint(x: r, y: height - r), -1, 1),
            (CGPoint(x: r, y: r), -1, -1),
            (CGPoint(x: width - r, y: r), 1, -1),
        ]
        let power = 2 / max(exponent, 2)
        let count = max(segments, 2)
        for (index, corner) in corners.enumerated() {
            for step in 0...count {
                let angle = (CGFloat(index) + CGFloat(step) / CGFloat(count)) * .pi / 2
                let cosine = cos(angle), sine = sin(angle)
                let point = CGPoint(
                    x: corner.centre.x + r * copysign(pow(abs(cosine), power), cosine),
                    y: corner.centre.y + r * copysign(pow(abs(sine), power), sine)
                )
                if index == 0, step == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
        }
        path.closeSubpath()
        return path
    }
}

/// The masks and strokes a card wears for its outline (#2949): one place
/// for the window, a source's own card, and the default.
public enum ZoomOutlineLayers {
    /// Masks `layer` to `path`, a `size` box in its own space; nil takes the
    /// outline's mask off (a mask of anyone else's is left alone).
    public static func mask(_ layer: CALayer, path: CGPath?, size: CGSize) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard let path else {
            if layer.mask is ZoomOutlineMaskLayer { layer.mask = nil }
            return
        }
        let mask = (layer.mask as? ZoomOutlineMaskLayer) ?? ZoomOutlineMaskLayer()
        mask.frame = CGRect(origin: .zero, size: size)
        mask.path = path
        if layer.mask !== mask { layer.mask = mask }
    }

    /// Draws a rim of `width` along `path`, inside it, on `layer` — the
    /// outline's own edge, where a border would follow a circular corner and
    /// leave the tile's diagonal bare; nil takes it off.
    public static func stroke(_ layer: CALayer, path: CGPath?, size: CGSize, width: CGFloat, color: CGColor?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let existing = layer.sublayers?.first { $0 is ZoomOutlineStrokeLayer } as? ZoomOutlineStrokeLayer
        guard let path, width > 0, let color else {
            existing?.removeFromSuperlayer()
            return
        }
        let stroke = existing ?? ZoomOutlineStrokeLayer()
        stroke.frame = CGRect(origin: .zero, size: size)
        stroke.path = path
        stroke.fillColor = nil
        stroke.strokeColor = color
        // Twice the rim, centred on the edge: the card's mask keeps the
        // inner half.
        stroke.lineWidth = width * 2
        if stroke.superlayer !== layer { layer.addSublayer(stroke) }
    }
}

final class ZoomOutlineMaskLayer: CAShapeLayer {}
final class ZoomOutlineStrokeLayer: CAShapeLayer {}

/// Tends a flying card to its source's outline (#2949), frame by frame: the
/// card's mask is the outline `ZoomRestingOutline.pose` gives for where the
/// flight stands (read off the corner the drivers sweep) at the card's size,
/// so the window lands on the face's outline pixel for pixel and takes off
/// from it on an open.
///
/// ⚠️ ONE FRAME AHEAD. A display link reads the presentation layer, and
/// what it sets is drawn a frame later: at the fastest part of a present the
/// card grows ~12 pt a frame, and a mask a frame behind would clip its edge.
/// The size is carried forward to the link's target time from the last two
/// samples; at a landing, where the card comes to rest, the two agree.
///
/// ⚠️ AHEAD ON GROWTH ONLY. On a shrink the carried size is SMALLER than the
/// card being drawn, and the mask, anchored at the card's top-left, cut a
/// frame of travel off its right and bottom edges: measured on a map face's
/// grab close, the outline at 251 × 468 on a card presented at 276 × 537. A
/// live grab's page follows the card's own frame under its own window
/// (`SnapPageGrab`), so the page stuck out right and below the card, chrome
/// and all — the owner's film of 2026-12-18, for the length of the landing
/// once #3005 slowed it. A mask a frame behind a shrinking card is larger
/// than the card, and the card's own bounds clip the difference.
@MainActor
final class ZoomFlightOutline: NSObject {
    private weak var card: (any ZoomFlightCard)?
    private let outline: ZoomRestingOutline
    private var link: CADisplayLink?
    private var last: (time: CFTimeInterval, size: CGSize)?
    private var hasBeenInWindow = false

    private init(card: any ZoomFlightCard, outline: ZoomRestingOutline) {
        self.card = card
        self.outline = outline
        super.init()
    }

    /// `card` flies toward `outline` (the source card's), if it states one;
    /// it carries its driver, which stops once the card has left the screen.
    static func install(on card: any ZoomFlightCard, outline: ZoomRestingOutline?) {
        guard let outline else { return }
        let driver = ZoomFlightOutline(card: card, outline: outline)
        objc_setAssociatedObject(card, &ZoomFlightOutlineKey.driver, driver, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        let target = ZoomFlightOutlineTick(driver)
        let link = CADisplayLink(target: target, selector: #selector(ZoomFlightOutlineTick.tick(_:)))
        link.add(to: .main, forMode: .common)
        driver.link = link
    }

    /// A flight re-framed mid-air (`ZoomFlight.lateFramed`): the new window
    /// is the outline, the card it now holds wears none.
    static func transfer(from old: any ZoomFlightCard, to new: any ZoomFlightCard, outline: ZoomRestingOutline?) {
        if let driver = driver(of: old) {
            driver.finish()
            objc_setAssociatedObject(old, &ZoomFlightOutlineKey.driver, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
        install(on: new, outline: outline)
        posed(new)
    }

    /// The driver `card` carries, if any.
    static func driver(of card: UIView) -> ZoomFlightOutline? {
        objc_getAssociatedObject(card, &ZoomFlightOutlineKey.driver) as? ZoomFlightOutline
    }

    /// A pose set outside any animation (the take-off's source pose, the
    /// page's): the outline at once, from the model, so the first frame
    /// drawn already wears it.
    static func posed(_ card: UIView) {
        guard UIView.inheritedAnimationDuration == 0, let driver = driver(of: card) else { return }
        driver.apply(size: card.bounds.size, corner: card.layer.cornerRadius)
    }

    fileprivate func tick() {
        guard let card else { return stop() }
        guard card.window != nil else {
            if hasBeenInWindow { finish() }
            return
        }
        hasBeenInWindow = true
        let layer = card.layer.presentation() ?? card.layer
        let size = layer.bounds.size
        let now = link?.timestamp ?? CACurrentMediaTime()
        let ahead = (link?.targetTimestamp ?? now) - now
        let carried = Self.carried(size, from: last, now: now, ahead: ahead)
        last = (now, size)
        apply(size: carried, corner: layer.cornerRadius)
    }

    /// `size` carried `ahead` seconds forward at the speed it GREW since
    /// `last`; a shrinking side stays at its presented length (see the type).
    /// Pure.
    nonisolated static func carried(
        _ size: CGSize, from last: (time: CFTimeInterval, size: CGSize)?, now: CFTimeInterval, ahead: CFTimeInterval
    ) -> CGSize {
        guard let last, now - last.time > 0.001, ahead > 0 else { return size }
        let k = CGFloat(min(ahead / (now - last.time), 2))
        let grownWidth = max(size.width - last.size.width, 0)
        let grownHeight = max(size.height - last.size.height, 0)
        return CGSize(width: size.width + grownWidth * k, height: size.height + grownHeight * k)
    }

    private func apply(size: CGSize, corner: CGFloat) {
        guard let card, size.width > 0.5, size.height > 0.5 else { return }
        let page = ZoomFlight.screenCornerRadius(behind: card.superview ?? card)
        let progress = ZoomRestingOutline.progress(corner: corner, resting: card.zoomRestingCornerRadius, page: page)
        // Read again each frame: a source that measures its face again at a
        // dismissal's staging (the map laid it since) updates it on the card.
        let pose = (card.zoomRestingOutline ?? outline).pose(progress: progress, size: size, corner: corner)
        card.applyZoomOutline(
            ZoomRestingOutline.path(size: size, radius: pose.radius, exponent: pose.exponent), size: size
        )
    }

    fileprivate func finish() {
        card?.applyZoomOutline(nil, size: .zero)
        stop()
    }

    private func stop() {
        link?.invalidate()
        link = nil
    }
}

private enum ZoomFlightOutlineKey {
    nonisolated(unsafe) static var driver: UInt8 = 0
}

/// The link's target, weak: the card carries the driver, the link must not.
private final class ZoomFlightOutlineTick: NSObject {
    weak var driver: ZoomFlightOutline?
    init(_ driver: ZoomFlightOutline) { self.driver = driver }
    @MainActor @objc func tick(_ link: CADisplayLink) {
        guard let driver else { return link.invalidate() }
        driver.tick()
    }
}
