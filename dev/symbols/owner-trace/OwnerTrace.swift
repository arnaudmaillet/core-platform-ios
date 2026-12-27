// OwnerTrace: the shared half of the owner's glyph generators (#2415, #2416,
// #2433, #2434, #2456–#2459). Each glyph's own `gen-<name>.swift` is a recipe
// that this file is prepended to (`dev/symbols/owner-trace/run.sh`).
//
// What it does, in the order a recipe calls it:
// 1. Reads a drawing's alpha (`Raster`), and makes it exact where the drawing
//    is meant to be: mirrored about an axis, averaged over n rotations, or
//    reflected about a diagonal (`mirrored`, `rotated`, `reflectedDiagonal`).
// 2. Traces the ink's edge at half coverage (marching squares, linear
//    interpolation), smooths it lightly and joins it by Catmull-Rom cubics
//    (`trace`). Nothing is upscaled: the curve comes from the 64 px samples.
// 3. Builds the rest from CoreGraphics' path booleans: the stroke set to the
//    recipe's weight (`setStroke`; the set's 6.4 units), silhouettes, gaps
//    and cut-outs.
// 4. Writes each symbol as the set's template (head, three masters with one
//    outline, a 4-unit side margin, #1566; the box's middle on the cap
//    height's middle, as the retired `dev/symbols/gen.swift` did, #1128) and a 160 px thumbnail.
//
// The template writer is gen-map.swift's (#2413; removed with the map glyph by #2617).
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - Raster

/// A drawing's coverage, 0…1, y down, one sample per pixel.
struct Raster {
    let w: Int, h: Int
    var a: [Double]

    init(w: Int, h: Int, a: [Double]) { self.w = w; self.h = h; self.a = a }

    /// The alpha of a black-on-transparent PNG.
    init(png path: String) {
        let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil)!
        let img = CGImageSourceCreateImageAtIndex(src, 0, nil)!
        w = img.width; h = img.height
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        let p = ctx.data!.bindMemory(to: UInt8.self, capacity: w * h * 4)
        var out = [Double](repeating: 0, count: w * h)
        // CGContext rows run bottom-up in memory order for this context: row 0 is the top.
        for y in 0..<h { for x in 0..<w { out[y * w + x] = Double(p[(y * w + x) * 4 + 3]) / 255 } }
        a = out
    }

    subscript(x: Int, y: Int) -> Double {
        guard x >= 0, y >= 0, x < w, y < h else { return 0 }
        return a[y * w + x]
    }

    /// Bilinear coverage at a pixel-centre coordinate.
    func sample(_ x: Double, _ y: Double) -> Double {
        let x0 = Int(floor(x)), y0 = Int(floor(y))
        let fx = x - Double(x0), fy = y - Double(y0)
        return self[x0, y0] * (1 - fx) * (1 - fy) + self[x0 + 1, y0] * fx * (1 - fy)
            + self[x0, y0 + 1] * (1 - fx) * fy + self[x0 + 1, y0 + 1] * fx * fy
    }

    /// Ink bounding box (coverage > 0.5), in pixel-edge coordinates.
    var inkBox: CGRect {
        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h { for x in 0..<w where self[x, y] > 0.5 {
            minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
        } }
        return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }

    /// Coverage-weighted centre, in pixel-centre coordinates (+0.5 = edge coords).
    var centroid: CGPoint {
        var sx = 0.0, sy = 0.0, s = 0.0
        for y in 0..<h { for x in 0..<w { let v = self[x, y]; sx += v * Double(x); sy += v * Double(y); s += v } }
        return CGPoint(x: sx / s + 0.5, y: sy / s + 0.5)
    }

    func map(_ f: (Double, Double) -> Double) -> Raster {
        var out = self
        for y in 0..<h { for x in 0..<w { out.a[y * w + x] = f(Double(x) + 0.5, Double(y) + 0.5) } }
        return out
    }

    /// Averaged with its mirror image about the vertical line x = axis
    /// (edge coordinates): left and right become exactly alike.
    func mirrored(axis: Double) -> Raster {
        map { x, y in (sample(x - 0.5, y - 0.5) + sample(2 * axis - x - 0.5, y - 0.5)) / 2 }
    }

    /// Averaged over `n` rotations about `c` (edge coordinates).
    func rotated(_ n: Int, about c: CGPoint) -> Raster {
        map { x, y in
            var s = 0.0
            for k in 0..<n {
                let t = 2 * Double.pi * Double(k) / Double(n)
                let dx = x - c.x, dy = y - c.y
                s += sample(c.x + dx * cos(t) - dy * sin(t) - 0.5, c.y + dx * sin(t) + dy * cos(t) - 0.5)
            }
            return s / Double(n)
        }
    }

    /// Averaged with its reflection about the line through `c` at 45°,
    /// running bottom left to top right (y down): (dx, dy) → (−dy, −dx).
    func reflectedDiagonal(about c: CGPoint) -> Raster {
        map { x, y in
            let dx = x - c.x, dy = y - c.y
            return (sample(x - 0.5, y - 0.5) + sample(c.x - dy - 0.5, c.y - dx - 0.5)) / 2
        }
    }

    /// Only the samples whose centre `keep` accepts.
    func masked(_ keep: (CGPoint) -> Bool) -> Raster {
        var out = self
        for y in 0..<h { for x in 0..<w where !keep(CGPoint(x: Double(x) + 0.5, y: Double(y) + 0.5)) { out.a[y * w + x] = 0 } }
        return out
    }
}

// MARK: - Tracing

/// The ink's edge at half coverage, as closed polylines in edge coordinates.
func isolines(_ r: Raster, level: Double = 0.5) -> [[CGPoint]] {
    // Sample grid: the pixel centres, padded with one ring of zeros.
    let W = r.w + 2, H = r.h + 2
    func v(_ i: Int, _ j: Int) -> Double { r[i - 1, j - 1] }
    // An edge point is keyed by its cell edge: horizontal edges (i, j)–(i+1, j)
    // and vertical edges (i, j)–(i, j+1).
    struct Key: Hashable { let i: Int, j: Int, vertical: Bool }
    func point(_ k: Key) -> CGPoint {
        let (i2, j2) = k.vertical ? (k.i, k.j + 1) : (k.i + 1, k.j)
        let a = v(k.i, k.j), b = v(i2, j2)
        let t = (level - a) / (b - a)
        let x = Double(k.i) + (Double(i2 - k.i)) * t, y = Double(k.j) + (Double(j2 - k.j)) * t
        return CGPoint(x: x - 0.5, y: y - 0.5) // grid index 1 is pixel centre 0.5
    }
    var next: [Key: Key] = [:]
    for j in 0..<(H - 1) {
        for i in 0..<(W - 1) {
            let tl = v(i, j) > level, tr = v(i + 1, j) > level, br = v(i + 1, j + 1) > level, bl = v(i, j + 1) > level
            let top = Key(i: i, j: j, vertical: false), bottom = Key(i: i, j: j + 1, vertical: false)
            let left = Key(i: i, j: j, vertical: true), right = Key(i: i + 1, j: j, vertical: true)
            // Segments oriented with the ink on their left (y down: clockwise outer loops).
            var segs: [(Key, Key)] = []
            let idx = (tl ? 8 : 0) | (tr ? 4 : 0) | (br ? 2 : 0) | (bl ? 1 : 0)
            switch idx {
            case 0, 15: break
            case 1: segs = [(left, bottom)]
            case 2: segs = [(bottom, right)]
            case 3: segs = [(left, right)]
            case 4: segs = [(right, top)]
            case 6: segs = [(bottom, top)]
            case 7: segs = [(left, top)]
            case 8: segs = [(top, left)]
            case 9: segs = [(top, bottom)]
            case 11: segs = [(top, right)]
            case 12: segs = [(right, left)]
            case 13: segs = [(right, bottom)]
            case 14: segs = [(bottom, left)]
            case 5, 10:
                let centre = (v(i, j) + v(i + 1, j) + v(i + 1, j + 1) + v(i, j + 1)) / 4 > level
                if idx == 5 { segs = centre ? [(left, top), (right, bottom)] : [(left, bottom), (right, top)] }
                else { segs = centre ? [(top, right), (bottom, left)] : [(top, left), (bottom, right)] }
            default: break
            }
            for (a, b) in segs { next[a] = b }
        }
    }
    var loops: [[CGPoint]] = []
    var seen: Set<Key> = []
    for start in next.keys where !seen.contains(start) {
        var loop: [CGPoint] = []
        var k = start
        while !seen.contains(k), let n = next[k] {
            seen.insert(k); loop.append(point(k)); k = n
        }
        if loop.count > 3 { loops.append(loop) }
    }
    return loops
}

func length(_ p: [CGPoint]) -> Double {
    zip(p, p.dropFirst() + [p[0]]).reduce(0) { $0 + hypot($1.0.x - $1.1.x, $1.0.y - $1.1.y) }
}

/// Points every `step` along a closed polyline.
func resample(_ p: [CGPoint], step: Double) -> [CGPoint] {
    let total = length(p)
    let n = max(8, Int((total / step).rounded()))
    let ds = total / Double(n)
    var out: [CGPoint] = []
    var i = 0, acc = 0.0
    var a = p[0], b = p[1 % p.count]
    var seg = hypot(b.x - a.x, b.y - a.y)
    for k in 0..<n {
        let target = Double(k) * ds
        while acc + seg < target && i < p.count * 2 {
            acc += seg; i += 1
            a = p[i % p.count]; b = p[(i + 1) % p.count]
            seg = hypot(b.x - a.x, b.y - a.y)
        }
        let t = seg > 0 ? (target - acc) / seg : 0
        out.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
    }
    return out
}

/// A light Gaussian smoothing of a closed polyline (sigma in pixels).
func smooth(_ p: [CGPoint], sigma: Double, step: Double) -> [CGPoint] {
    guard sigma > 0 else { return p }
    let n = p.count
    let radius = Int(ceil(3 * sigma / step))
    let weights = (-radius...radius).map { exp(-pow(Double($0) * step, 2) / (2 * sigma * sigma)) }
    let total = weights.reduce(0, +)
    return (0..<n).map { i in
        var x = 0.0, y = 0.0
        for (k, w) in weights.enumerated() {
            let q = p[((i + k - radius) % n + n) % n]
            x += q.x * w; y += q.y * w
        }
        return CGPoint(x: x / total, y: y / total)
    }
}

/// A closed Catmull-Rom path through `p`.
func closedCurve(_ p: [CGPoint]) -> CGPath {
    let path = CGMutablePath()
    let n = p.count
    path.move(to: p[0])
    for i in 0..<n {
        let p0 = p[(i - 1 + n) % n], p1 = p[i], p2 = p[(i + 1) % n], p3 = p[(i + 2) % n]
        path.addCurve(to: p2,
                      control1: CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6),
                      control2: CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6))
    }
    path.closeSubpath()
    return path
}

/// An open Catmull-Rom path through `p` (ends repeated).
func openCurve(_ p: [CGPoint]) -> CGPath {
    let path = CGMutablePath()
    path.move(to: p[0])
    for i in 0..<(p.count - 1) {
        let p0 = p[max(i - 1, 0)], p1 = p[i], p2 = p[i + 1], p3 = p[min(i + 2, p.count - 1)]
        path.addCurve(to: p2,
                      control1: CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6),
                      control2: CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6))
    }
    return path
}

/// The drawing's ink as a filled path: its half-coverage edge, smoothed by
/// `sigma` px and joined by a cubic every `node` px. Loops shorter than
/// `minLength` px (specks) are dropped.
func trace(_ r: Raster, sigma: Double = 0.7, node: Double = 1.6, minLength: Double = 4) -> CGPath {
    let path = CGMutablePath()
    for loop in isolines(r) where length(loop) >= minLength {
        let fine = resample(loop, step: 0.2)
        let soft = smooth(fine, sigma: sigma, step: 0.2)
        path.addPath(closedCurve(resample(soft, step: node)))
    }
    return path.normalized(using: .evenOdd)
}

// MARK: - Path helpers

func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
func pts(_ xy: [(CGFloat, CGFloat)]) -> [CGPoint] { xy.map { CGPoint(x: $0.0, y: $0.1) } }

func stroked(_ p: CGPath, _ w: CGFloat) -> CGPath {
    p.copy(strokingWithWidth: w, lineCap: .round, lineJoin: .round, miterLimit: 10)
}
func line(_ a: CGPoint, _ b: CGPoint) -> CGPath {
    let p = CGMutablePath(); p.move(to: a); p.addLine(to: b); return p
}
func circle(_ c: CGPoint, _ r: CGFloat) -> CGPath {
    CGPath(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r), transform: nil)
}
/// Grown (k > 0) or shrunk (k < 0) by |k| all round, corners rounded.
func offset(_ p: CGPath, _ k: CGFloat) -> CGPath {
    if abs(k) < 1e-6 { return p }
    let band = stroked(p, 2 * abs(k))
    return k > 0 ? p.union(band) : p.subtracting(band)
}
func area(_ p: CGPath) -> Double {
    // Shoelace over a flattened copy (nonzero-normalised paths only).
    var total = 0.0
    var first = CGPoint.zero, last = CGPoint.zero
    var pts: [CGPoint] = []
    func flush() {
        guard pts.count > 2 else { pts = []; return }
        for i in 0..<pts.count { let a = pts[i], b = pts[(i + 1) % pts.count]; total += Double(a.x * b.y - b.x * a.y) / 2 }
        pts = []
    }
    p.applyWithBlock { el in
        let e = el.pointee
        switch e.type {
        case .moveToPoint: flush(); first = e.points[0]; last = first; pts.append(first)
        case .addLineToPoint: last = e.points[0]; pts.append(last)
        case .addQuadCurveToPoint:
            let c = e.points[0], q = e.points[1]
            for k in 1...8 { let t = CGFloat(k) / 8; pts.append(CGPoint(x: (1-t)*(1-t)*last.x + 2*(1-t)*t*c.x + t*t*q.x, y: (1-t)*(1-t)*last.y + 2*(1-t)*t*c.y + t*t*q.y)) }
            last = q
        case .addCurveToPoint:
            let c1 = e.points[0], c2 = e.points[1], q = e.points[2]
            for k in 1...12 {
                let t = CGFloat(k) / 12, u = 1 - t
                pts.append(CGPoint(x: u*u*u*last.x + 3*u*u*t*c1.x + 3*u*t*t*c2.x + t*t*t*q.x,
                                   y: u*u*u*last.y + 3*u*u*t*c1.y + 3*u*t*t*c2.y + t*t*t*q.y))
            }
            last = q
        case .closeSubpath: flush(); last = first
        @unknown default: break
        }
    }
    flush()
    return abs(total)
}
/// Perimeter of every contour (flattened).
func perimeter(_ p: CGPath) -> Double {
    var total = 0.0
    var first = CGPoint.zero, last = CGPoint.zero
    func add(_ q: CGPoint) { total += Double(hypot(q.x - last.x, q.y - last.y)); last = q }
    p.applyWithBlock { el in
        let e = el.pointee
        switch e.type {
        case .moveToPoint: first = e.points[0]; last = first
        case .addLineToPoint: add(e.points[0])
        case .addQuadCurveToPoint:
            let s = last, c = e.points[0], q = e.points[1]
            for k in 1...8 { let t = CGFloat(k) / 8; add(CGPoint(x: (1-t)*(1-t)*s.x + 2*(1-t)*t*c.x + t*t*q.x, y: (1-t)*(1-t)*s.y + 2*(1-t)*t*c.y + t*t*q.y)) }
        case .addCurveToPoint:
            let s = last, c1 = e.points[0], c2 = e.points[1], q = e.points[2]
            for k in 1...12 {
                let t = CGFloat(k) / 12, u = 1 - t
                add(CGPoint(x: u*u*u*s.x + 3*u*u*t*c1.x + 3*u*t*t*c2.x + t*t*t*q.x, y: u*u*u*s.y + 3*u*u*t*c1.y + 3*u*t*t*c2.y + t*t*t*q.y))
            }
        case .closeSubpath: add(first)
        @unknown default: break
        }
    }
    return total
}
/// A line drawing's stroke width: area over half the perimeter.
func strokeWidth(_ p: CGPath) -> Double { 2 * area(p) / perimeter(p) }

/// A line drawing re-weighted to `target` px: grown or shrunk by half the
/// difference, all round.
func setStroke(_ p: CGPath, to target: CGFloat) -> CGPath {
    offset(p, (target - CGFloat(strokeWidth(p))) / 2)
}

/// The subpaths of a path, each as its own path.
func subpaths(_ p: CGPath) -> [CGPath] {
    var out: [CGMutablePath] = []
    p.applyWithBlock { el in
        let e = el.pointee
        switch e.type {
        case .moveToPoint: out.append(CGMutablePath()); out[out.count - 1].move(to: e.points[0])
        case .addLineToPoint: out[out.count - 1].addLine(to: e.points[0])
        case .addQuadCurveToPoint: out[out.count - 1].addQuadCurve(to: e.points[1], control: e.points[0])
        case .addCurveToPoint: out[out.count - 1].addCurve(to: e.points[2], control1: e.points[0], control2: e.points[1])
        case .closeSubpath: out[out.count - 1].closeSubpath()
        @unknown default: break
        }
    }
    return out
}

/// Everything the outer contours enclose: the shape with its holes filled.
func silhouette(_ p: CGPath) -> CGPath {
    let loops = subpaths(p)
    var result = CGMutablePath() as CGPath
    for (i, loop) in loops.enumerated() {
        let probe = loop.currentPoint
        let inside = loops.enumerated().contains { j, other in
            j != i && other.boundingBoxOfPath.contains(loop.boundingBoxOfPath) && other.contains(probe, using: .evenOdd)
        }
        if !inside { result = result.union(loop) }
    }
    return result
}

/// The area of a path's convex hull: the shape the eye closes round the ink
/// (its points flattened as `area` flattens them, then a monotone chain).
func hullArea(_ p: CGPath) -> Double {
    var points: [CGPoint] = []
    var last = CGPoint.zero
    p.applyWithBlock { el in
        let e = el.pointee
        switch e.type {
        case .moveToPoint, .addLineToPoint: last = e.points[0]; points.append(last)
        case .addQuadCurveToPoint:
            let c = e.points[0], q = e.points[1]
            for k in 1...8 { let t = CGFloat(k) / 8; points.append(CGPoint(x: (1-t)*(1-t)*last.x + 2*(1-t)*t*c.x + t*t*q.x, y: (1-t)*(1-t)*last.y + 2*(1-t)*t*c.y + t*t*q.y)) }
            last = q
        case .addCurveToPoint:
            let c1 = e.points[0], c2 = e.points[1], q = e.points[2]
            for k in 1...12 {
                let t = CGFloat(k) / 12, u = 1 - t
                points.append(CGPoint(x: u*u*u*last.x + 3*u*u*t*c1.x + 3*u*t*t*c2.x + t*t*t*q.x,
                                      y: u*u*u*last.y + 3*u*u*t*c1.y + 3*u*t*t*c2.y + t*t*t*q.y))
            }
            last = q
        default: break
        }
    }
    points.sort { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
    func cross(_ o: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat { (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x) }
    var hull: [CGPoint] = []
    for q in points { while hull.count >= 2 && cross(hull[hull.count - 2], hull[hull.count - 1], q) <= 0 { hull.removeLast() }; hull.append(q) }
    let lower = hull.count + 1
    for q in points.reversed() { while hull.count >= lower && cross(hull[hull.count - 2], hull[hull.count - 1], q) <= 0 { hull.removeLast() }; hull.append(q) }
    guard hull.count > 3 else { return 0 }
    hull.removeLast()
    var twice: CGFloat = 0
    for i in 0..<hull.count { let a = hull[i], b = hull[(i + 1) % hull.count]; twice += a.x * b.y - b.x * a.y }
    return Double(abs(twice) / 2)
}

/// A glyph's optical size (#2894, the owner 2026-12-13: "le poids visuel doit
/// être identique"): ⁴√(w · h · hull), the geometric mean of its ink box's
/// mean side, √(w·h), and its hull's side, √hull. The box alone lets a
/// circle read smaller than a square of the same box, the hull alone blows
/// up a sparse diagonal (a key); their mean varies least across the system's
/// own base shapes (SF Symbols' circle, square, app, octagon, hexagon, seal,
/// shield, triangle, diamond, heart, star, capsule, oval, rectangles at
/// 17 pt: 6.3 % against 7.1 % for the hull, 7.4 % for the box).
func opticalSize(_ p: CGPath) -> CGFloat {
    let box = p.boundingBoxOfPath
    return CGFloat(pow(Double(box.width * box.height) * hullArea(p), 0.25))
}

func transformed(_ p: CGPath, _ t: CGAffineTransform) -> CGPath {
    var t = t
    return p.copy(using: &t)!
}
/// Mirrored about the vertical line x = axis.
func flippedX(_ p: CGPath, axis: CGFloat) -> CGPath {
    transformed(p, CGAffineTransform(translationX: 2 * axis, y: 0).scaledBy(x: -1, y: 1))
}
func rect(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) -> CGPath {
    CGPath(rect: CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0), transform: nil)
}

// MARK: - Output

func fmt(_ v: CGFloat) -> String {
    let r = (v * 1000).rounded() / 1000
    var s = String(format: "%.3f", Double(r))
    while s.hasSuffix("0") { s.removeLast() }
    if s.hasSuffix(".") { s.removeLast() }
    return s == "-0" ? "0" : s
}

func svgData(_ path: CGPath) -> String {
    var out = ""
    path.applyWithBlock { el in
        let e = el.pointee
        switch e.type {
        case .moveToPoint: out += "M\(fmt(e.points[0].x)) \(fmt(e.points[0].y))"
        case .addLineToPoint: out += "L\(fmt(e.points[0].x)) \(fmt(e.points[0].y))"
        case .addQuadCurveToPoint:
            out += "Q\(fmt(e.points[0].x)) \(fmt(e.points[0].y)) \(fmt(e.points[1].x)) \(fmt(e.points[1].y))"
        case .addCurveToPoint:
            out += "C\(fmt(e.points[0].x)) \(fmt(e.points[0].y)) \(fmt(e.points[1].x)) \(fmt(e.points[1].y)) \(fmt(e.points[2].x)) \(fmt(e.points[2].y))"
        case .closeSubpath: out += "Z"
        @unknown default: break
        }
    }
    return out
}

/// `path`'s contours as polygons, every curve cut finely enough that no edge
/// strays `tolerance` drawing units from it (#3179).
func polygons(_ path: CGPath, tolerance: CGFloat = 0.004) -> [[CGPoint]] {
    var out: [[CGPoint]] = [], last = CGPoint.zero
    func add(_ p: CGPoint) {
        if let end = out[out.count - 1].last, hypot(end.x - p.x, end.y - p.y) < 0.002 { return }
        out[out.count - 1].append(p)
    }
    func cubic(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) {
        // Cut in n, a cubic strays from its chords by at most 0.75 · bend / n².
        let bend = max(hypot(a.x - 2 * b.x + c.x, a.y - 2 * b.y + c.y), hypot(b.x - 2 * c.x + d.x, b.y - 2 * c.y + d.y))
        let n = max(1, Int((0.75 * bend / tolerance).squareRoot().rounded(.up)))
        for k in 1...n {
            let t = CGFloat(k) / CGFloat(n), u = 1 - t
            let (wa, wb, wc, wd) = (u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t)
            add(CGPoint(x: wa * a.x + wb * b.x + wc * c.x + wd * d.x, y: wa * a.y + wb * b.y + wc * c.y + wd * d.y))
        }
    }
    splitAtExtremes(path).applyWithBlock { el in
        let e = el.pointee
        switch e.type {
        case .moveToPoint: out.append([e.points[0]]); last = e.points[0]
        case .addLineToPoint: add(e.points[0]); last = e.points[0]
        case .addCurveToPoint: cubic(last, e.points[0], e.points[1], e.points[2]); last = e.points[2]
        default: break
        }
    }
    return out.compactMap { loop in
        var loop = loop
        if let a = loop.first, let b = loop.last, loop.count > 1, hypot(a.x - b.x, a.y - b.y) < 0.002 { loop.removeLast() }
        return loop.count > 2 ? loop : nil
    }
}

struct Layer { let path: CGPath; let cls: String; let preview: CGColor }
let primaryClass = "monochrome-0 multicolor-0:tintColor hierarchical-0:primary SFSymbolsPreview000000"
let badgeClass = "monochrome-1 multicolor-1:systemRedColor hierarchical-1:secondary SFSymbolsPreviewFF3B30"
let ink = CGColor(red: 0, green: 0, blue: 0, alpha: 1)
let red = CGColor(red: 1, green: 0.23, blue: 0.19, alpha: 1)

/// Writes symbolsets in the set's template. `scale` is template units per
/// drawing pixel; every symbol of a family is placed by one `box` (drawing
/// px), so a swap between them never moves the glyph.
struct TemplateWriter {
    let head: String
    let outDir: String
    let previewDir: String
    let scale: CGFloat
    let box: CGRect
    /// The drawing's x the glyph's advance is centred on (`centreX` in the
    /// manifest, #3057), when not its ink box's middle: a glyph whose weight
    /// the owner balanced on their canvas (the profiles with a badge, whose
    /// badge reaches further right than the head) sits in a bubble or a
    /// button by that balance, not by its box. The ink stays where it is; the
    /// side margins grow on one side only.
    var centreX: CGFloat? = nil

    static let capMid: CGFloat = -70.459 / 2 + 2.2
    static let columns: [(String, CGFloat)] = [("Ultralight-S", 559.711), ("Regular-S", 1449.84), ("Black-S", 2933.4)]
    static let sideMargin: CGFloat = 4

    init(headPath: String, outDir: String, previewDir: String, scale: CGFloat, box: CGRect, centreX: CGFloat? = nil) {
        head = try! String(contentsOfFile: headPath, encoding: .utf8)
        self.outDir = outDir; self.previewDir = previewDir; self.scale = scale; self.box = box
        self.centreX = centreX
    }

    /// The transform from drawing px to the template's glyph coordinates.
    var placement: CGAffineTransform {
        CGAffineTransform(translationX: -box.minX * scale, y: Self.capMid - box.midY * scale).scaledBy(x: scale, y: scale)
    }

    func write(_ name: String, _ layers: [Layer]) {
        // `GRID=<dir>`: the same faces on the owner's own 64 grid, for their
        // animation generators (`dev/symbols/animated`, #3179).
        if let dir = ProcessInfo.processInfo.environment["GRID"] { writeGrid(name, layers, to: dir) }
        let t = placement
        let placed = layers.map { Layer(path: transformed($0.path, t), cls: $0.cls, preview: $0.preview) }
        let minX = min(0, placed.map { $0.path.boundingBoxOfPath.minX }.min()!)
        let maxX = placed.map { $0.path.boundingBoxOfPath.maxX }.max()!
        let shift = CGAffineTransform(translationX: -minX, y: 0)
        let shifted = placed.map { Layer(path: transformed($0.path, shift), cls: $0.cls, preview: $0.preview) }
        let width = maxX - minX
        var guides = head
        let marginRE = try! NSRegularExpression(pattern: "<line id=\"(left|right)-margin-[^>]*/>\\n?")
        guides = marginRE.stringByReplacingMatches(in: guides, range: NSRange(guides.startIndex..., in: guides), withTemplate: "")
        var margins = "", symbols = ""
        // Where the advance is centred, in the shifted glyph's units: its
        // ink's middle, or the drawing's `centreX`.
        let middle = centreX.map { ($0 - box.minX) * scale - minX } ?? width / 2
        let half = max(middle, width - middle) + Self.sideMargin
        for (weight, centre) in Self.columns {
            let left = centre - width / 2
            let l = left + middle - half, r = left + middle + half
            margins += "  <line id=\"left-margin-\(weight)\" style=\"fill:none;stroke:#00AEEF;stroke-width:0.5;opacity:1.0;\" x1=\"\(fmt(l))\" x2=\"\(fmt(l))\" y1=\"600.785\" y2=\"720.121\"/>\n"
            margins += "  <line id=\"right-margin-\(weight)\" style=\"fill:none;stroke:#00AEEF;stroke-width:0.5;opacity:1.0;\" x1=\"\(fmt(r))\" x2=\"\(fmt(r))\" y1=\"600.785\" y2=\"720.121\"/>\n"
            symbols += "  <g id=\"\(weight)\" transform=\"matrix(1 0 0 1 \(fmt(left)) 696)\">\n"
            for l in shifted { symbols += "   <path class=\"\(l.cls)\" d=\"\(svgData(l.path))\"/>\n" }
            symbols += "  </g>\n"
        }
        guides = guides.replacingOccurrences(of: " </g>\n \n", with: "")
        if let r = guides.range(of: " </g>", options: .backwards) {
            guides.replaceSubrange(r, with: margins + " </g>")
        }
        guides = guides.replacingOccurrences(of: "Generated from badge.plus", with: "core-platform \(name)")
        let svg = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 1.1//EN" "http://www.w3.org/Graphics/SVG/1.1/DTD/svg11.dtd">
        <svg version="1.1" xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="3300" height="2200">
         <!--glyph: "", point size: 100.0, template writer version: "101"-->
         <style>.monochrome-0 {fill:#000000}
        .monochrome-1 {fill:#000000}
        .multicolor-0:tintColor {fill:#007AFF}
        .multicolor-1:systemRedColor {fill:#FF3B30}
        .hierarchical-0:primary {fill:#212121}
        .hierarchical-1:secondary {fill:#8E8E8E}
        .SFSymbolsPreview000000 {fill:#000000;opacity:1.0}
        .SFSymbolsPreviewFF3B30 {fill:#FF3B30;opacity:1.0}
        </style>
         \(guides)
         <g id="Symbols">
        \(symbols) </g>
        </svg>
        """
        let dir = "\(outDir)/\(name).symbolset"
        try! FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try! svg.write(toFile: "\(dir)/\(name).svg", atomically: true, encoding: .utf8)
        let contents = """
        {
          "info" : {
            "author" : "xcode",
            "version" : 1
          },
          "symbols" : [
            {
              "filename" : "\(name).svg",
              "idiom" : "universal"
            }
          ]
        }
        """
        try! contents.write(toFile: "\(dir)/Contents.json", atomically: true, encoding: .utf8)
        let ext = shifted.map { $0.path.boundingBoxOfPath }.reduce(CGRect.null) { $0.union($1) }
        print("wrote \(name): \(fmt(width)) × \(fmt(ext.height)) units, top \(fmt(ext.minY)) bottom \(fmt(ext.maxY))")
        thumbnail(name, shifted)
    }

    /// The faces as polygons in the drawing's own units, with the scale the
    /// template gives them: `<dir>/<name>.json` (`GRID`, #3179).
    func writeGrid(_ name: String, _ layers: [Layer], to dir: String) {
        let faces = layers.map { layer in
            polygons(layer.path).map { $0.map { [Double(fmt($0.x))!, Double(fmt($0.y))!] } }
        }
        let grid: [String: Any] = ["name": name, "scale": Double(scale), "layers": faces]
        try! FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try! JSONSerialization.data(withJSONObject: grid).write(to: URL(fileURLWithPath: "\(dir)/\(name).json"))
    }

    func thumbnail(_ name: String, _ layers: [Layer]) {
        let px = 160
        let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: px, height: px))
        ctx.translateBy(x: 20, y: CGFloat(px) - 20); ctx.scaleBy(x: 1.0, y: -1.0)
        ctx.translateBy(x: 0, y: 80)
        for l in layers { ctx.addPath(l.path); ctx.setFillColor(l.preview); ctx.fillPath() }
        try? FileManager.default.createDirectory(atPath: previewDir, withIntermediateDirectories: true)
        let url = URL(fileURLWithPath: "\(previewDir)/\(name).png")
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil); CGImageDestinationFinalize(dest)
    }
}

/// A debug overlay: the traced path (red, translucent) over the drawing,
/// `zoom` px per drawing px. Used for the README's "traced over the drawing".
func overlay(_ r: Raster, _ paths: [CGPath], zoom: Int = 8, to file: String) {
    let W = r.w * zoom, H = r.h * zoom
    let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
    for y in 0..<r.h { for x in 0..<r.w where r[x, y] > 0 {
        ctx.setFillColor(CGColor(gray: 1 - 0.55 * r[x, y], alpha: 1))
        ctx.fill(CGRect(x: x * zoom, y: (r.h - 1 - y) * zoom, width: zoom, height: zoom))
    } }
    ctx.translateBy(x: 0, y: CGFloat(H)); ctx.scaleBy(x: CGFloat(zoom), y: -CGFloat(zoom))
    let colours = [CGColor(red: 1, green: 0.1, blue: 0.2, alpha: 0.45), CGColor(red: 0.1, green: 0.4, blue: 1, alpha: 0.45)]
    for (i, p) in paths.enumerated() {
        ctx.addPath(p); ctx.setFillColor(colours[i % 2]); ctx.fillPath()
        ctx.addPath(p); ctx.setStrokeColor(colours[i % 2].copy(alpha: 1)!); ctx.setLineWidth(1.5 / CGFloat(zoom)); ctx.strokePath()
    }
    let url = URL(fileURLWithPath: file)
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, ctx.makeImage()!, nil); CGImageDestinationFinalize(dest)
}

/// Loops (from `subpaths`) joined back into one even-odd shape.
func joined(_ loops: [CGPath]) -> CGPath {
    let p = CGMutablePath()
    for l in loops { p.addPath(l) }
    return p.normalized(using: .evenOdd)
}

// MARK: - The slash (#2457), shared by every crossed-out glyph

/// The slash a crossed-out drawing adds to its plain one: the ink in `crossed`
/// farther than `clear` px from any ink in `plain`, fitted by a 45° line
/// (top left to bottom right, y down). Returns its centre line's two ends:
/// the ink's extent along the line, less the drawing's half stroke.
func slashLine(crossed: Raster, plain: Raster, clear: Int = 3, halfStroke: CGFloat = 2) -> (CGPoint, CGPoint) {
    var b = 0.0, n = 0.0, lo = Double.infinity, hi = -Double.infinity
    for y in 0..<crossed.h { for x in 0..<crossed.w where crossed[x, y] > 0.5 {
        var near = false
        for dy in -clear...clear { for dx in -clear...clear where plain[x + dx, y + dy] > 0.2 { near = true } }
        if near { continue }
        let fx = Double(x) + 0.5, fy = Double(y) + 0.5
        b += fy - fx; n += 1
        lo = min(lo, (fx + fy) / 2); hi = max(hi, (fx + fy) / 2)
    } }
    b /= n
    let d = halfStroke / sqrt(2)
    // On y = x + b, a point whose (x + y) / 2 is s sits at x = s - b/2.
    return (pt(lo - b / 2 + d, lo + b / 2 + d), pt(hi - b / 2 - d, hi + b / 2 - d))
}

/// `shape` crossed by the slash `a`–`b`: the slash stroked at `sw`, and, when
/// `gap` > 0, a clear band that wide cut along its upper-right side only,
/// as the owner's filled drawings have it. The band runs past both ends.
func crossed(_ shape: CGPath, _ a: CGPoint, _ b: CGPoint, sw: CGFloat, gap: CGFloat) -> CGPath {
    let slash = stroked(line(a, b), sw)
    guard gap > 0 else { return shape.union(slash) }
    let len = hypot(b.x - a.x, b.y - a.y)
    let u = CGPoint(x: (b.x - a.x) / len, y: (b.y - a.y) / len)
    let n = CGPoint(x: u.y, y: -u.x) // upper right, y down
    let o = sw / 2 + gap / 2
    let a2 = pt(a.x + n.x * o - u.x * gap, a.y + n.y * o - u.y * gap), b2 = pt(b.x + n.x * o + u.x * gap, b.y + n.y * o + u.y * gap)
    let band = line(a2, b2).copy(strokingWithWidth: gap, lineCap: .butt, lineJoin: .round, miterLimit: 10)
    // Round the band's ends with the slash's caps, so the cut follows them.
    let ends = stroked(line(a, b), sw + 2 * gap).subtracting(stroked(line(a, b), sw))
    let cut = band.union(ends.intersection(offset(band, gap)))
    return shape.subtracting(cut).union(slash)
}

extension Raster {
    /// Averaged with its mirror image about the horizontal line y = axis.
    func mirroredY(axis: Double) -> Raster {
        map { x, y in (sample(x - 0.5, y - 0.5) + sample(x - 0.5, 2 * axis - y - 0.5)) / 2 }
    }
    /// One pixel set by hand (a drawing's 1 px nick, filled before tracing).
    func patched(_ x: Int, _ y: Int, _ v: Double) -> Raster {
        var out = self; out.a[y * w + x] = v; return out
    }
}
func moved(_ p: CGPath, _ dx: CGFloat, _ dy: CGFloat) -> CGPath { transformed(p, CGAffineTransform(translationX: dx, y: dy)) }

// MARK: - The owner's vectors

// For the glyphs the owner drew as vectors, taken as drawn rather than traced:
// the house (#2617) and the speech bubble (#2643).

/// An SVG path's `d` (M L H V C Q A Z, absolute or relative), arcs as cubics.
func svgPath(_ d: String) -> CGPath {
    var tokens: [String] = [], cur = ""
    func flush() { if !cur.isEmpty { tokens.append(cur); cur = "" } }
    for ch in d {
        if ch.isLetter { flush(); tokens.append(String(ch)) }
        else if ch == "," || ch == " " || ch == "\n" { flush() }
        else if ch == "-" { flush(); cur.append(ch) }
        else if ch == "." && cur.contains(".") { flush(); cur.append(ch) }
        else { cur.append(ch) }
    }
    flush()
    let path = CGMutablePath()
    var i = 0, cmd: Character = "M", p = CGPoint.zero, start = CGPoint.zero
    func num() -> CGFloat { defer { i += 1 }; return CGFloat(Double(tokens[i])!) }
    while i < tokens.count {
        if let c = tokens[i].first, c.isLetter { cmd = c; i += 1 }
        let rel = cmd.isLowercase
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { rel ? CGPoint(x: p.x + x, y: p.y + y) : CGPoint(x: x, y: y) }
        switch cmd.uppercased().first! {
        case "M": p = at(num(), num()); start = p; path.move(to: p); cmd = rel ? "l" : "L"
        case "L": p = at(num(), num()); path.addLine(to: p)
        case "H": let x = num(); p = CGPoint(x: rel ? p.x + x : x, y: p.y); path.addLine(to: p)
        case "V": let y = num(); p = CGPoint(x: p.x, y: rel ? p.y + y : y); path.addLine(to: p)
        case "C":
            let c1 = at(num(), num()), c2 = at(num(), num()), e = at(num(), num())
            path.addCurve(to: e, control1: c1, control2: c2); p = e
        case "Q":
            let c = at(num(), num()), e = at(num(), num())
            path.addQuadCurve(to: e, control: c); p = e
        case "A":
            let rx = num(), ry = num(), rotation = num()
            precondition(rotation == 0, "a rotated arc")
            let large = num() != 0, sweep = num() != 0
            let e = at(num(), num())
            arc(from: p, to: e, rx: rx, ry: ry, large: large, sweep: sweep, into: path); p = e
        case "Z": path.closeSubpath(); p = start
        default: fatalError("unsupported path command \(cmd)")
        }
    }
    return path
}

/// An SVG arc without rotation, y down: an ellipse's is drawn as a circle's
/// in a space squashed to rx = ry, then stretched back.
func arc(from a: CGPoint, to b: CGPoint, rx: CGFloat, ry: CGFloat, large: Bool, sweep: Bool, into path: CGMutablePath) {
    let k = rx / ry
    let a = CGPoint(x: a.x, y: a.y * k), b = CGPoint(x: b.x, y: b.y * k)
    let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    let half = hypot(b.x - a.x, b.y - a.y) / 2
    let r = max(rx, half)
    let h = sqrt(max(0, r * r - half * half))
    // The centre sits on the chord's normal; SVG's flags pick the side.
    let n = CGPoint(x: -(b.y - a.y) / (2 * half), y: (b.x - a.x) / (2 * half))
    let sign: CGFloat = large == sweep ? -1 : 1
    let c = CGPoint(x: mid.x + sign * h * n.x, y: mid.y + sign * h * n.y)
    let from = atan2(a.y - c.y, a.x - c.x), to = atan2(b.y - c.y, b.x - c.x)
    // `sweep` is clockwise on screen (y down), which is CoreGraphics'
    // counter-clockwise in these flipped coordinates.
    path.addArc(center: c, radius: r, startAngle: from, endAngle: to, clockwise: !sweep,
                transform: CGAffineTransform(scaleX: 1, y: 1 / k))
}

/// The `d` attributes of an SVG file, in order.
func paths(in file: String) -> [String] {
    let s = try! String(contentsOfFile: file, encoding: .utf8)
    let re = try! NSRegularExpression(pattern: " d=\"([^\"]+)\"")
    return re.matches(in: s, range: NSRange(s.startIndex..., in: s)).map { String(s[Range($0.range(at: 1), in: s)!]) }
}

/// Each curve split at its horizontal and vertical extremes, so no control
/// point stands outside the ink. The symbol compiler sizes a glyph's image by
/// its control points: an ellipse's arcs, cut anywhere by the booleans,
/// reach past its edge and grow the image by a few points (#2643).
func splitAtExtremes(_ p: CGPath) -> CGPath {
    let out = CGMutablePath()
    var last = CGPoint.zero
    func lerp(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint { CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t) }
    /// The t in (0, 1) where one coordinate of the cubic turns.
    func turns(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> [CGFloat] {
        // The derivative's quadratic, divided by 3: qa t² + qb t + qc.
        let qa = -a + 3 * b - 3 * c + d, qb = 2 * (a - 2 * b + c), qc = b - a
        var roots: [CGFloat] = []
        if abs(qa) < 1e-9 {
            if abs(qb) > 1e-9 { roots = [-qc / qb] }
        } else {
            let disc = qb * qb - 4 * qa * qc
            if disc >= 0 { roots = [(-qb + disc.squareRoot()) / (2 * qa), (-qb - disc.squareRoot()) / (2 * qa)] }
        }
        return roots.filter { $0 > 1e-4 && $0 < 1 - 1e-4 }
    }
    func cubic(_ p0: CGPoint, _ c1: CGPoint, _ c2: CGPoint, _ p3: CGPoint) {
        let ts = (turns(p0.x, c1.x, c2.x, p3.x) + turns(p0.y, c1.y, c2.y, p3.y)).sorted()
        var (a, b, c, d) = (p0, c1, c2, p3), done: CGFloat = 0
        for t in ts {
            // `t` on the whole curve is `u` on what is left of it.
            let u = (t - done) / (1 - done)
            guard u > 1e-4 && u < 1 - 1e-4 else { continue }
            let ab = lerp(a, b, u), bc = lerp(b, c, u), cd = lerp(c, d, u)
            let abc = lerp(ab, bc, u), bcd = lerp(bc, cd, u), m = lerp(abc, bcd, u)
            out.addCurve(to: m, control1: ab, control2: abc)
            (a, b, c) = (m, bcd, cd)
            done = t
        }
        out.addCurve(to: d, control1: b, control2: c)
    }
    p.applyWithBlock { el in
        let e = el.pointee
        switch e.type {
        case .moveToPoint: out.move(to: e.points[0]); last = e.points[0]
        case .addLineToPoint: out.addLine(to: e.points[0]); last = e.points[0]
        case .addQuadCurveToPoint:
            let q = e.points[0], end = e.points[1]
            cubic(last, lerp(last, q, 2.0 / 3), lerp(end, q, 2.0 / 3), end); last = end
        case .addCurveToPoint:
            cubic(last, e.points[0], e.points[1], e.points[2]); last = e.points[2]
        case .closeSubpath: out.closeSubpath()
        @unknown default: break
        }
    }
    return out
}

// MARK: - An SVG drawing's ink (#2693)

// The owner's icon family (`icones-famille`, #2693) is drawn as SVG strokes,
// fills and masks on a 64 grid. `ink(of:weight:)` turns a file into the one
// path it paints, with CoreGraphics' booleans, as a browser would draw it:
// each element in order, black ink added and white painted over, a mask
// keeping its element where the mask is white, a group's transform applied.

/// One element's attributes, as written.
struct SVGElement {
    let name: String
    let attributes: [String: String]
    func number(_ key: String, _ fallback: CGFloat = 0) -> CGFloat {
        attributes[key].flatMap { Double($0) }.map { CGFloat($0) } ?? fallback
    }
}

/// An SVG `transform` list (translate, rotate, scale, matrix), applied left
/// to right as SVG composes it.
func svgTransform(_ s: String) -> CGAffineTransform {
    let re = try! NSRegularExpression(pattern: "(translate|rotate|scale|matrix)\\(([^)]*)\\)")
    var t = CGAffineTransform.identity
    for m in re.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
        let kind = String(s[Range(m.range(at: 1), in: s)!])
        let v = s[Range(m.range(at: 2), in: s)!].split(whereSeparator: { $0 == " " || $0 == "," }).compactMap { Double($0) }.map { CGFloat($0) }
        let step: CGAffineTransform
        switch kind {
        case "translate": step = CGAffineTransform(translationX: v[0], y: v.count > 1 ? v[1] : 0)
        case "scale": step = CGAffineTransform(scaleX: v[0], y: v.count > 1 ? v[1] : v[0])
        case "rotate":
            let a = v[0] * .pi / 180
            if v.count == 3 {
                step = CGAffineTransform(translationX: v[1], y: v[2]).rotated(by: a).translatedBy(x: -v[1], y: -v[2])
            } else {
                step = CGAffineTransform(rotationAngle: a)
            }
        default: step = CGAffineTransform(a: v[0], b: v[1], c: v[2], d: v[3], tx: v[4], ty: v[5])
        }
        // SVG's list applies its last item first: t = t ∘ step.
        t = step.concatenating(t)
    }
    return t
}

/// The ink an SVG file paints, its strokes at `weight` times the drawn
/// width (1: as drawn). Fills keep their geometry, except the owner's
/// corner fillets: small solid patches (no stroke, every piece under 6 units)
/// that round an inner corner between two strokes. Drawn for the 5-unit
/// stroke, they would stick out of a thinner one, so at another weight they
/// are rebuilt: the strokes' inner corners rounded where the patches were, at
/// the drawn radius times `weight` (a closing: grown, then shrunk).
func ink(of file: String, weight: CGFloat = 1) -> CGPath {
    var s = try! String(contentsOfFile: file, encoding: .utf8)
    // Masks first, by id, then taken out of the drawing.
    var masks: [String: CGPath] = [:]
    let maskRE = try! NSRegularExpression(pattern: "<mask id=\"([^\"]+)\"[^>]*>(.*?)</mask>", options: [.dotMatchesLineSeparators])
    for m in maskRE.matches(in: s, range: NSRange(s.startIndex..., in: s)).reversed() {
        let id = String(s[Range(m.range(at: 1), in: s)!]), body = String(s[Range(m.range(at: 2), in: s)!])
        masks[id] = paint(body, weight: weight, masks: [:], white: true)
        s.removeSubrange(Range(m.range, in: s)!)
    }
    var fillets: [CGPath] = []
    let drawing = paint(s, weight: weight, masks: masks, white: false, fillets: &fillets, collects: weight != 1)
    guard !fillets.isEmpty else { return drawing }
    let zone = fillets.map { offset(CGPath(rect: $0.boundingBoxOfPath, transform: nil), 1.5) }.reduce(CGPath(rect: .zero, transform: nil) as CGPath) { $0.union($1) }
    let radius = 2 * weight
    let closed = offset(offset(drawing, radius), -radius)
    return drawing.union(closed.intersection(zone))
}

/// Paints `markup`'s elements in order. `white` (a mask's body): white ink
/// is what counts and black paints it out; otherwise the reverse.
func paint(_ markup: String, weight: CGFloat, masks: [String: CGPath], white: Bool) -> CGPath {
    var none: [CGPath] = []
    return paint(markup, weight: weight, masks: masks, white: white, fillets: &none, collects: false)
}

/// The same, setting aside the corner fillets (`ink(of:weight:)`) in
/// `fillets` when `collects`.
func paint(_ markup: String, weight: CGFloat, masks: [String: CGPath], white: Bool,
           fillets: inout [CGPath], collects: Bool) -> CGPath {
    var region = CGPath(rect: .zero, transform: nil) as CGPath
    var groups: [CGAffineTransform] = [.identity]
    let tagRE = try! NSRegularExpression(pattern: "<(/?)(g|path|circle|ellipse|rect|line)\\b([^>]*?)(/?)>")
    let attrRE = try! NSRegularExpression(pattern: "([a-zA-Z-]+)=\"([^\"]*)\"")
    for m in tagRE.matches(in: markup, range: NSRange(markup.startIndex..., in: markup)) {
        let closing = !m.range(at: 1).isEmptyRange(in: markup)
        let name = String(markup[Range(m.range(at: 2), in: markup)!])
        let body = String(markup[Range(m.range(at: 3), in: markup)!])
        var attributes: [String: String] = [:]
        for a in attrRE.matches(in: body, range: NSRange(body.startIndex..., in: body)) {
            attributes[String(body[Range(a.range(at: 1), in: body)!])] = String(body[Range(a.range(at: 2), in: body)!])
        }
        if name == "g" {
            if closing { groups.removeLast() } else {
                let t = attributes["transform"].map(svgTransform) ?? .identity
                groups.append(t.concatenating(groups.last!))
                if !m.range(at: 4).isEmptyRange(in: markup) { groups.removeLast() }
            }
            continue
        }
        let e = SVGElement(name: name, attributes: attributes)
        var shape: CGPath
        switch name {
        case "path": shape = svgPath(attributes["d"] ?? "")
        case "circle": shape = circle(pt(e.number("cx"), e.number("cy")), e.number("r"))
        case "ellipse":
            let rx = e.number("rx"), ry = e.number("ry")
            shape = CGPath(ellipseIn: CGRect(x: e.number("cx") - rx, y: e.number("cy") - ry, width: 2 * rx, height: 2 * ry), transform: nil)
        case "rect":
            let r = CGRect(x: e.number("x"), y: e.number("y"), width: e.number("width"), height: e.number("height"))
            let rx = e.number("rx", e.number("ry"))
            shape = rx > 0 ? CGPath(roundedRect: r, cornerWidth: rx, cornerHeight: rx, transform: nil) : CGPath(rect: r, transform: nil)
        default: shape = line(pt(e.number("x1"), e.number("y1")), pt(e.number("x2"), e.number("y2")))
        }
        if let t = attributes["transform"] { shape = transformed(shape, svgTransform(t)) }
        shape = transformed(shape, groups.last!)
        let fill = attributes["fill"] ?? "#000", stroke = attributes["stroke"] ?? "none"
        if collects, name == "path", stroke == "none", fill != "none", attributes["mask"] == nil,
           subpaths(shape).allSatisfy({ max($0.boundingBoxOfPath.width, $0.boundingBoxOfPath.height) < 6 }) {
            fillets.append(shape)
            continue
        }
        var painted: [(CGPath, String)] = []
        if fill != "none" {
            let rule: CGPathFillRule = attributes["fill-rule"] == "evenodd" ? .evenOdd : .winding
            painted.append((shape.normalized(using: rule), fill))
        }
        if stroke != "none" {
            let cap: CGLineCap = attributes["stroke-linecap"] == "round" ? .round : attributes["stroke-linecap"] == "square" ? .square : .butt
            let join: CGLineJoin = attributes["stroke-linejoin"] == "round" ? .round : attributes["stroke-linejoin"] == "bevel" ? .bevel : .miter
            let w = e.number("stroke-width", 1) * weight
            painted.append((shape.copy(strokingWithWidth: w, lineCap: cap, lineJoin: join, miterLimit: 4), stroke))
        }
        for (var area, color) in painted {
            if let id = attributes["mask"]?.replacingOccurrences(of: "url(#", with: "").replacingOccurrences(of: ")", with: ""),
               let mask = masks[id] {
                area = area.intersection(mask)
            }
            let isWhite = ["#fff", "#ffffff", "white"].contains(color.lowercased())
            region = isWhite == white ? region.union(area) : region.subtracting(area)
        }
    }
    return region
}

extension NSRange {
    func isEmptyRange(in s: String) -> Bool { location == NSNotFound || length == 0 }
}
