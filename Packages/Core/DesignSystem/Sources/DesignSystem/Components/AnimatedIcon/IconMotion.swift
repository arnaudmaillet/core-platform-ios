import UIKit

/// An icon's animations as the app ships them (#3179): the owner's own
/// drawings and timing, sampled at 60 images a second into polygons and where
/// each stands at each image (`dev/symbols/animated`). DesignSystem draws them
/// itself, so an animated icon needs no Lottie.
struct IconMotion: Decodable, Sendable {
    /// The files' own rate.
    static let imagesPerSecond: Double = 60

    /// By name: `fill` and `empty` for an on/off icon, with their
    /// `…OverMedia`, `tap` for the others, with `tapOutline` where the
    /// outline moves alike (a selector's tab, which fades one into the other).
    let motions: [String: Motion]
    /// Polygons on the owner's 64 grid.
    private let paths: [[CGFloat]]
    /// The path of a piece whose points move, at each image.
    private let series: [[Int]]?
    /// Six numbers per image, or six in all for what never moves.
    private let tracks: [[CGFloat]]
    /// The Messages tab's dot, and what it takes off the bubble.
    let badge: Badge?

    struct Motion: Decodable, Sendable {
        /// The last image's number.
        let frames: Int
        /// The box the ink ever takes: x0, y0, x1, y1.
        private let reach: [CGFloat]
        fileprivate let layers: [Layer]
        var box: CGRect { CGRect(x: reach[0], y: reach[1], width: reach[2] - reach[0], height: reach[3] - reach[1]) }
    }

    struct Badge: Decodable, Sendable {
        fileprivate let cut: [Int]
        fileprivate let dot: [Int]
        /// The clearance round the dot: its middle and its radius.
        fileprivate let clear: [CGFloat]
    }

    fileprivate struct Layer: Decodable, Sendable {
        /// 0: the ink at rest. 1: the colour of "on".
        let tone: Int
        let from: Int
        let until: Int
        /// Path and track, filled by parity.
        let fill: [[Int]]?
        let line: Line?
        /// Path and track: what the layer is drawn only under, or only outside.
        let zone: [[Int]]?
        let inside: Bool?
        /// Lines taken off what the layer draws.
        let cuts: [Line]?
    }

    fileprivate struct Line: Decodable, Sendable {
        let path: Int
        let track: Int
        let width: CGFloat
        /// How much of it is drawn, at each image, and from where: its
        /// beginning when nothing says otherwise.
        let until: [CGFloat]
        let since: [CGFloat]?
    }

    // MARK: - Reading

    @MainActor private static var read: [AnimatedIcon.Symbol: IconMotion] = [:]

    /// `symbol`'s animations, read once.
    @MainActor
    static func of(_ symbol: AnimatedIcon.Symbol) -> IconMotion? {
        if let known = read[symbol] { return known }
        guard let url = Bundle.module.url(forResource: symbol.rawValue, withExtension: "json", subdirectory: "IconMotions"),
              let data = try? Data(contentsOf: url), let motion = try? JSONDecoder().decode(IconMotion.self, from: data)
        else {
            assertionFailure("no motion for \(symbol)")
            return nil
        }
        read[symbol] = motion
        return motion
    }

    // MARK: - Drawing

    /// Draws `motion` at `image` in `context`, whose space is the 64 grid.
    /// Between two images nothing is blended: at 60 a second, the nearest is
    /// the drawing's own.
    func draw(_ motion: Motion, image: Int, rest: CGColor, on active: CGColor, in context: CGContext) {
        for layer in motion.layers where image >= layer.from && image < layer.until {
            let colour = layer.tone == 0 ? rest : active
            context.saveGState()
            if let zone = layer.zone {
                let area = outline(zone, at: image)
                if layer.inside == true {
                    context.addPath(area)
                    context.clip()
                    paint(layer, at: image, colour, in: context)
                } else {
                    // Everything but the zone: drawn whole, the zone rubbed out.
                    context.beginTransparencyLayer(auxiliaryInfo: nil)
                    paint(layer, at: image, colour, in: context)
                    context.setBlendMode(.destinationOut)
                    context.addPath(area)
                    context.fillPath()
                    context.endTransparencyLayer()
                }
            } else if let cuts = layer.cuts {
                context.beginTransparencyLayer(auxiliaryInfo: nil)
                paint(layer, at: image, colour, in: context)
                context.setBlendMode(.destinationOut)
                for line in cuts { stroke(line, at: image, colour, in: context) }
                context.endTransparencyLayer()
            } else {
                paint(layer, at: image, colour, in: context)
            }
            context.restoreGState()
        }
    }

    /// Takes the dot's clearance off what is drawn, and draws the dot.
    func drawBadge(_ colour: CGColor, in context: CGContext) {
        guard let badge else { return }
        context.saveGState()
        context.setBlendMode(.destinationOut)
        context.addPath(outline(badge.cut.map { [$0] }, at: 0))
        context.fillPath(using: .evenOdd)
        // The cut stops at the resting bubble's edge: the circle takes the
        // rest where the moving one leans past it.
        let (x, y, radius) = (badge.clear[0], badge.clear[1], badge.clear[2])
        context.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius))
        context.restoreGState()
        context.setFillColor(colour)
        context.addPath(outline(badge.dot.map { [$0] }, at: 0))
        context.fillPath()
    }

    private func paint(_ layer: Layer, at image: Int, _ colour: CGColor, in context: CGContext) {
        if let fill = layer.fill {
            context.setFillColor(colour)
            context.addPath(outline(fill, at: image))
            context.fillPath(using: .evenOdd)
        }
        if let line = layer.line { stroke(line, at: image, colour, in: context) }
    }

    private func stroke(_ line: Line, at image: Int, _ colour: CGColor, in context: CGContext) {
        context.saveGState()
        let until = line.until[min(image, line.until.count - 1)]
        let since = line.since.map { $0[min(image, $0.count - 1)] } ?? 0
        context.concatenate(stand(line.track, at: image))
        context.setStrokeColor(colour)
        context.setLineWidth(line.width)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.addLines(between: Self.part(of: points(line.path, at: image), from: since, to: until))
        context.strokePath()
        context.restoreGState()
    }

    /// The part of a line between two shares of its length.
    static func part(of line: [CGPoint], from since: CGFloat, to until: CGFloat) -> [CGPoint] {
        guard since > 0 || until < 1 else { return line }
        let steps = zip(line, line.dropFirst()).map { hypot($1.x - $0.x, $1.y - $0.y) }
        let whole = steps.reduce(0, +), start = since * whole, end = until * whole
        var kept: [CGPoint] = [], gone: CGFloat = 0
        for (index, step) in steps.enumerated() {
            defer { gone += step }
            guard step > 0, gone <= end, gone + step >= start else { continue }
            let a = line[index], b = line[index + 1]
            func at(_ length: CGFloat) -> CGPoint {
                let share = min(max((length - gone) / step, 0), 1)
                return CGPoint(x: a.x + (b.x - a.x) * share, y: a.y + (b.y - a.y) * share)
            }
            if kept.isEmpty { kept.append(at(start)) }
            kept.append(at(end))
        }
        return kept
    }

    /// A path's points at an image: a number below zero names a series.
    private func points(_ path: Int, at image: Int) -> [CGPoint] {
        let known = path < 0 ? series.map { $0[-1 - path][min(image, $0[-1 - path].count - 1)] } ?? 0 : path
        let numbers = paths[known]
        return stride(from: 0, to: numbers.count, by: 2).map { CGPoint(x: numbers[$0], y: numbers[$0 + 1]) }
    }

    /// Pieces (a path, and its track when it has one) as one outline.
    private func outline(_ pieces: [[Int]], at image: Int) -> CGPath {
        let whole = CGMutablePath()
        for piece in pieces {
            whole.addLines(between: points(piece[0], at: image), transform: piece.count > 1 ? stand(piece[1], at: image) : .identity)
            whole.closeSubpath()
        }
        return whole
    }

    private func stand(_ track: Int, at image: Int) -> CGAffineTransform {
        let numbers = tracks[track], first = min(image * 6, numbers.count - 6)
        return CGAffineTransform(
            a: numbers[first], b: numbers[first + 1], c: numbers[first + 2], d: numbers[first + 3],
            tx: numbers[first + 4], ty: numbers[first + 5]
        )
    }
}
