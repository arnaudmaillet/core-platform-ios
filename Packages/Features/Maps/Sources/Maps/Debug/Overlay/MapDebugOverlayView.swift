// ⚠️ THE WHOLE FILE: DEBUG only — the map's debug overlay (#2981).
#if DEBUG
import UIKit

/// What one of the overlay's views draws (#2981): strokes, labels on a dark
/// plate, and plates of lines. Built from the map's state at each draw.
struct MapDebugDrawing {
    struct Stroke {
        let path: CGPath
        let color: UIColor
        let width: CGFloat
        let dash: [CGFloat]
        let fill: UIColor?
        /// Drawn over a dark line a little wider: a white mark stays legible
        /// on the light map.
        let outlined: Bool
    }

    struct Label {
        let text: String
        let point: CGPoint
        let color: UIColor
        /// Where `point` is on the label: centred on it, or the label just
        /// under it.
        let below: Bool
    }

    /// Lines on a plate, `origin` its top left (or its bottom left when
    /// `fromBottom`).
    struct Plate {
        let lines: [(text: String, color: UIColor)]
        let origin: CGPoint
        let fromBottom: Bool
    }

    var strokes: [Stroke] = []
    var labels: [Label] = []
    var plates: [Plate] = []

    var isEmpty: Bool { strokes.isEmpty && labels.isEmpty && plates.isEmpty }

    mutating func stroke(
        _ path: CGPath, _ color: UIColor, width: CGFloat = 1.5, dash: [CGFloat] = [], fill: UIColor? = nil,
        outlined: Bool = false
    ) {
        strokes.append(Stroke(path: path, color: color, width: width, dash: dash, fill: fill, outlined: outlined))
    }

    mutating func line(
        _ from: CGPoint, _ to: CGPoint, _ color: UIColor, width: CGFloat = 1.5, dash: [CGFloat] = [],
        outlined: Bool = false
    ) {
        let path = CGMutablePath()
        path.move(to: from)
        path.addLine(to: to)
        stroke(path, color, width: width, dash: dash, outlined: outlined)
    }

    /// A line from `from` to `to` with a head at `to`.
    mutating func arrow(_ from: CGPoint, _ to: CGPoint, _ color: UIColor, width: CGFloat = 2, dash: [CGFloat] = []) {
        let length = hypot(to.x - from.x, to.y - from.y)
        guard length > 1 else { return }
        line(from, to, color, width: width, dash: dash)
        let ux = (to.x - from.x) / length, uy = (to.y - from.y) / length
        let head: CGFloat = 8
        let path = CGMutablePath()
        path.move(to: CGPoint(x: to.x - ux * head - uy * head * 0.5, y: to.y - uy * head + ux * head * 0.5))
        path.addLine(to: to)
        path.addLine(to: CGPoint(x: to.x - ux * head + uy * head * 0.5, y: to.y - uy * head - ux * head * 0.5))
        stroke(path, color, width: width)
    }

    mutating func circle(_ centre: CGPoint, _ radius: CGFloat, _ color: UIColor, width: CGFloat = 1.5,
                         dash: [CGFloat] = [], fill: UIColor? = nil, outlined: Bool = false) {
        let rect = CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2)
        stroke(CGPath(ellipseIn: rect, transform: nil), color, width: width, dash: dash, fill: fill, outlined: outlined)
    }

    mutating func rect(_ rect: CGRect, _ color: UIColor, corner: CGFloat = 0, width: CGFloat = 1.5,
                       dash: [CGFloat] = [], fill: UIColor? = nil) {
        let radius = min(corner, rect.width / 2, rect.height / 2)
        let path = radius > 0
            ? CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
            : CGPath(rect: rect, transform: nil)
        stroke(path, color, width: width, dash: dash, fill: fill)
    }

    /// A cone of half angle `half` (degrees) round `direction` from
    /// `origin`, out to `radius`.
    mutating func wedge(_ origin: CGPoint, direction: CGVector, half: Double, radius: CGFloat, _ color: UIColor,
                        width: CGFloat = 1, dash: [CGFloat] = []) {
        let centre = atan2(Double(direction.dy), Double(direction.dx))
        let spread = half * .pi / 180
        let path = CGMutablePath()
        path.move(to: origin)
        path.addArc(
            center: origin, radius: radius, startAngle: CGFloat(centre - spread), endAngle: CGFloat(centre + spread),
            clockwise: false
        )
        path.closeSubpath()
        stroke(path, color, width: width, dash: dash)
    }

    mutating func label(_ text: String, at point: CGPoint, _ color: UIColor = MapDebugPalette.text, below: Bool = false) {
        labels.append(Label(text: text, point: point, color: color, below: below))
    }

    mutating func plate(_ lines: [(text: String, color: UIColor)], at origin: CGPoint, fromBottom: Bool = false) {
        guard !lines.isEmpty else { return }
        plates.append(Plate(lines: lines, origin: origin, fromBottom: fromBottom))
    }
}

/// One of the overlay's views: draws what `build` answers, when asked
/// (`setNeedsDisplay`) — never on a clock of its own.
final class MapDebugCanvasView: UIView {
    var build: (() -> MapDebugDrawing)?

    static let font = UIFont.monospacedSystemFont(ofSize: 9, weight: .semibold)
    static let plateFont = UIFont.monospacedSystemFont(ofSize: 10, weight: .medium)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        contentMode = .redraw
        // Thin lines and 9 pt labels stay legible at 2×; a full-screen 3×
        // backing store redrawn while the map moves costs twice the pixels.
        contentScaleFactor = 2
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func draw(_ rect: CGRect) {
        guard let drawing = build?(), !drawing.isEmpty, let context = UIGraphicsGetCurrentContext() else { return }
        for stroke in drawing.strokes {
            context.saveGState()
            context.addPath(stroke.path)
            if let fill = stroke.fill {
                context.setFillColor(fill.cgColor)
                context.fillPath()
                context.addPath(stroke.path)
            }
            context.setLineDash(phase: 0, lengths: stroke.dash)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            if stroke.outlined {
                context.setStrokeColor(MapDebugPalette.plate.cgColor)
                context.setLineWidth(stroke.width + 2)
                context.strokePath()
                context.addPath(stroke.path)
            }
            context.setStrokeColor(stroke.color.cgColor)
            context.setLineWidth(stroke.width)
            context.strokePath()
            context.restoreGState()
        }
        for label in drawing.labels { draw(label) }
        for plate in drawing.plates { draw(plate) }
    }

    private func draw(_ label: MapDebugDrawing.Label) {
        let text = NSAttributedString(string: label.text, attributes: [.font: Self.font, .foregroundColor: label.color])
        let size = text.size()
        let origin = CGPoint(
            x: label.point.x - size.width / 2, y: label.below ? label.point.y + 3 : label.point.y - size.height / 2
        )
        let plate = CGRect(origin: origin, size: size).insetBy(dx: -3, dy: -1.5)
        MapDebugPalette.plate.setFill()
        UIBezierPath(roundedRect: plate, cornerRadius: 3).fill()
        text.draw(at: origin)
    }

    private func draw(_ plate: MapDebugDrawing.Plate) {
        let texts = plate.lines.map {
            NSAttributedString(string: $0.text, attributes: [.font: Self.plateFont, .foregroundColor: $0.color])
        }
        let lineHeight = ceil(Self.plateFont.lineHeight)
        let width = min(texts.map { $0.size().width }.max() ?? 0, bounds.width - plate.origin.x - 8)
        let height = lineHeight * CGFloat(texts.count)
        let top = plate.fromBottom ? plate.origin.y - height - 8 : plate.origin.y
        let frame = CGRect(x: plate.origin.x, y: top, width: width + 12, height: height + 8)
        MapDebugPalette.plate.setFill()
        UIBezierPath(roundedRect: frame, cornerRadius: 6).fill()
        for (index, text) in texts.enumerated() {
            text.draw(at: CGPoint(x: frame.minX + 6, y: frame.minY + 4 + lineHeight * CGFloat(index)))
        }
    }
}

/// The overlay over the faces (#2981): never touched, three views — what
/// stands (reach, groups, the three, the status, the log), what a pass did
/// (fades after it), and the gesture (fades after its release). It draws
/// when the map's state changes and while the map or its faces move; at
/// rest it asks for nothing.
final class MapDebugOverlayView: UIView {
    let base = MapDebugCanvasView()
    let changes = MapDebugCanvasView()
    let trace = MapDebugCanvasView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        for view in [base, changes, trace] {
            view.frame = bounds
            view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            addSubview(view)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }

    /// Draw again — everything, or only the gesture's view.
    func redraw(onlyTrace: Bool = false) {
        trace.setNeedsDisplay()
        guard !onlyTrace else { return }
        base.setNeedsDisplay()
        changes.setNeedsDisplay()
    }

    /// `view` at full opacity, then, after `hold` seconds, faded out over
    /// `fade` — by Core Animation, no frame asked of the app.
    static func showThenFade(_ view: UIView, hold: TimeInterval, fade: TimeInterval) {
        view.layer.removeAnimation(forKey: "fade")
        view.layer.opacity = 0
        let total = hold + fade
        let animation = CAKeyframeAnimation(keyPath: "opacity")
        animation.values = [1, 1, 0]
        animation.keyTimes = [0, NSNumber(value: hold / total), 1]
        animation.duration = total
        view.layer.add(animation, forKey: "fade")
    }

    /// `view` at full opacity, for as long as it lasts.
    static func show(_ view: UIView) {
        view.layer.removeAnimation(forKey: "fade")
        view.layer.opacity = 1
    }
}
#endif
