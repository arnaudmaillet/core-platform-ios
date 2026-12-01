// Builds core.home{,.fill,.badge,.badge.fill} (#2617): the owner's house
// crossed by a road with a side street, the Home tab's glyph. Nothing to
// trace: the owner's two SVGs are vectors on a 64 grid, taken as they are
// (as the magnifier's was, #2456). Read at run time from this folder.
// usage: ../../../owner-trace/run.sh gen-home.swift <template-head.svg> <Symbols.xcassets> <previews dir> [badge: set|clear]
//   env SCALE (template units per drawing unit), ROAD (road weight / wall weight),
//   NAME (the symbols' base name, core.home; the board renders `set` as core.home.set)
let args = CommandLine.arguments
let headPath = args[1], outDir = args[2], previewDir = args[3]
let badgeMode = args.count > 4 ? args[4] : "clear"
let env = ProcessInfo.processInfo.environment

// MARK: - The owner's paths

/// An SVG path's `d` (M L H V C A Z, absolute or relative), arcs as cubics.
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
        case "A":
            let r = num(); _ = num(); _ = num()
            let large = num() != 0, sweep = num() != 0
            let e = at(num(), num())
            arc(from: p, to: e, radius: r, large: large, sweep: sweep, into: path); p = e
        case "Z": path.closeSubpath(); p = start
        default: fatalError("unsupported path command \(cmd)")
        }
    }
    return path
}

/// A circular SVG arc (rx = ry, no rotation), y down.
func arc(from a: CGPoint, to b: CGPoint, radius: CGFloat, large: Bool, sweep: Bool, into path: CGMutablePath) {
    let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    let half = hypot(b.x - a.x, b.y - a.y) / 2
    let r = max(radius, half)
    let h = sqrt(max(0, r * r - half * half))
    // The centre sits on the chord's normal; SVG's flags pick the side.
    let n = CGPoint(x: -(b.y - a.y) / (2 * half), y: (b.x - a.x) / (2 * half))
    let sign: CGFloat = large == sweep ? -1 : 1
    let c = CGPoint(x: mid.x + sign * h * n.x, y: mid.y + sign * h * n.y)
    let from = atan2(a.y - c.y, a.x - c.x), to = atan2(b.y - c.y, b.x - c.x)
    // `sweep` is clockwise on screen (y down), which is CoreGraphics'
    // counter-clockwise in these flipped coordinates.
    path.addArc(center: c, radius: r, startAngle: from, endAngle: to, clockwise: !sweep)
}

/// The `d` attributes of an SVG file, in order.
func paths(in file: String) -> [String] {
    let s = try! String(contentsOfFile: file, encoding: .utf8)
    let re = try! NSRegularExpression(pattern: " d=\"([^\"]+)\"")
    return re.matches(in: s, range: NSRange(s.startIndex..., in: s)).map { String(s[Range($0.range(at: 1), in: s)!]) }
}

// accueil-route-rue.svg: [0] the house's centre line (stroke 5, round joins),
// [1] the road and the side street (stroke 5, butt caps), [2] the fillets.
// accueil-route-rue-plein.svg: the same house, and the road and the street
// carried past the walls ([1]), knocked out of the solid house.
let line = paths(in: "accueil-route-rue.svg"), solid = paths(in: "accueil-route-rue-plein.svg")
let house = svgPath(line[0])
let roads = svgPath(line[1])
let ownerFillets = svgPath(line[2])
let roadsThrough = svgPath(solid[1])
/// The owner's weight for the wall and the road alike (both files: 5).
let ownerStroke: CGFloat = 5
/// The owner's fillet radius (every `A3 3` in both files).
let filletR: CGFloat = 3

// MARK: - The set's weight and size

/// Template units per drawing unit: the house stands within the size guards
/// (AppSymbolSizeTests against the system's `house`, TabGlyphTests against
/// Messages, TabFacesTests against the gear).
let scale: CGFloat = Double(env["SCALE"] ?? "") ?? 1.65
/// The wall takes the set's 6.4 units (core.chats, core.settings).
let sw: CGFloat = 6.4 / scale
/// The road and the street keep the owner's ratio to the wall: 1 (both
/// drawn at 5 in accueil-route-rue.svg).
let roadRatio: CGFloat = Double(env["ROAD"] ?? "") ?? 1
let rw: CGFloat = sw * roadRatio

func butt(_ p: CGPath, _ w: CGFloat) -> CGPath {
    p.copy(strokingWithWidth: w, lineCap: .butt, lineJoin: .round, miterLimit: 10)
}
/// Every concave corner rounded to `k` (a closing: grown, then shrunk).
func closing(_ p: CGPath, _ k: CGFloat) -> CGPath { offset(offset(p, k), -k) }

/// The owner's fillets, rebuilt at any weight as the owner built them: each
/// an arc of r 3 tangent to a road's edge and to the STRAIGHT line of the
/// wall it meets (x = 10.5 or 53.5 for the walls, y = 53.5 for the floor,
/// offset by half the wall), or to the other road. Where the road meets the
/// wall's rounded corner, the owner's arc stays tangent to the straight line
/// and the room keeps its pointed tip (bottom left); a true fillet against
/// the curve (a plain closing) would blunt it.
/// `walls`: the three half-planes beyond the walls' lines; `ways`: the roads.
func fillets(walls: [CGPath], ways: CGPath) -> CGPath {
    walls.reduce(CGMutablePath() as CGPath) { pieces, wall in
        let joined = wall.union(ways)
        return pieces.union(closing(joined, filletR).subtracting(joined))
    }
}
func beyond(left x0: CGFloat, right x1: CGFloat, floor y1: CGFloat) -> [CGPath] {
    [rect(-40, -40, x0, 104), rect(x1, -40, 104, 104), rect(-40, y1, 104, 104)]
}
/// The house's centre lines (accueil-route-rue.svg): walls at x 10.5 and
/// 53.5, floor at y 53.5.
let wallL: CGFloat = 10.5, wallR: CGFloat = 53.5, floorY: CGFloat = 53.5

/// The outline at a weight: the wall and the roads welded into one contour,
/// every corner where they meet rounded as the owner drew it.
func outlineFace(wall: CGFloat, road: CGFloat) -> CGPath {
    let ways = butt(roads, road)
    let inner = beyond(left: wallL + wall / 2, right: wallR - wall / 2, floor: floorY - wall / 2)
    let edge = silhouette(stroked(house, wall))
    return stroked(house, wall).union(ways).union(fillets(walls: inner, ways: ways).intersection(edge))
}
/// The filled house at a weight, from the outline's geometry: the outline's
/// outer edge, so selecting the tab never moves or resizes the house, with
/// the road and the street knocked out as gaps the road's width that run
/// past the walls, the ink's corners at the gaps rounded as the owner's are.
func filledFace(wall: CGFloat, road: CGFloat) -> CGPath {
    let gaps = butt(roadsThrough, road)
    let outer = beyond(left: wallL - wall / 2, right: wallR + wall / 2, floor: floorY + wall / 2)
    let edge = silhouette(outlineFace(wall: wall, road: road))
    return edge.subtracting(gaps).subtracting(fillets(walls: outer, ways: gaps))
}

// At the owner's own weight the rebuilt faces match the owner's files.
let ownerOutline = stroked(house, ownerStroke).union(butt(roads, ownerStroke)).union(ownerFillets)
let ownerFilled = silhouette(stroked(house, ownerStroke)).subtracting(butt(roadsThrough, ownerStroke)).subtracting(svgPath(solid[2]))
let rebuiltOutline = outlineFace(wall: ownerStroke, road: ownerStroke), rebuiltFilled = filledFace(wall: ownerStroke, road: ownerStroke)
print("at the owner's weight, rebuilt vs drawn: outline \(fmt(area(rebuiltOutline.symmetricDifference(ownerOutline)))) u² of \(fmt(area(ownerOutline))), fill \(fmt(area(rebuiltFilled.symmetricDifference(ownerFilled)))) u² of \(fmt(area(ownerFilled)))")

let outline = outlineFace(wall: sw, road: rw)
let filled = filledFace(wall: sw, road: rw)

let box = outline.boundingBoxOfPath
print("scale \(fmt(scale)): wall \(fmt(sw)) drawing units (the owner's 5), road \(fmt(rw)); house \(fmt(box.width * scale)) × \(fmt(box.height * scale)) units")

// MARK: - The badge
//
// The set's final size and gap (core.chats.badge: r 11.6, gap 4.27 units),
// on the 45° ray of the roof's right shoulder (its arc: centre (45.5, 25.2),
// r 8, in accueil-route-rue.svg). `set`: on the shoulder's centre line, as
// the other tabs put theirs on their corner. `clear`: pushed out along the
// same ray until the clearance only touches the wall's outer edge, so the
// roof keeps its shoulder.
let shoulder = CGPoint(x: 45.5, y: 25.2), shoulderR: CGFloat = 8
let r: CGFloat = 11.6 / scale, gap: CGFloat = 32.0 / 3 * 0.4 / scale
let along: CGFloat = badgeMode == "set" ? shoulderR : shoulderR + sw / 2 + gap + r
let c = CGPoint(x: shoulder.x + along * sqrt(0.5), y: shoulder.y - along * sqrt(0.5))
/// Every convex corner rounded to `k` (an opening: shrunk, then grown).
func rounded(_ a: CGPath, _ k: CGFloat) -> CGPath { offset(offset(a, -k), k) }
/// Cuts the clearance, then rounds the cut's ends only near the badge.
func cut(_ a: CGPath, _ k: CGFloat) -> CGPath {
    let opened = a.subtracting(circle(c, r + gap))
    let near = circle(c, r + gap + 3 * k)
    return opened.subtracting(near).union(rounded(opened, k).intersection(near))
}

let name = env["NAME"] ?? "core.home"
let w = TemplateWriter(headPath: headPath, outDir: outDir, previewDir: previewDir, scale: scale, box: box)
w.write(name, [Layer(path: outline, cls: primaryClass, preview: ink)])
w.write("\(name).fill", [Layer(path: filled, cls: primaryClass, preview: ink)])
w.write("\(name).badge", [
    Layer(path: cut(outline, sw * 0.47), cls: primaryClass, preview: ink),
    Layer(path: circle(c, r), cls: badgeClass, preview: red),
])
w.write("\(name).badge.fill", [
    Layer(path: cut(filled, sw / 2), cls: primaryClass, preview: ink),
    Layer(path: circle(c, r), cls: badgeClass, preview: red),
])
print("badge \(badgeMode): centre (\(fmt(c.x)), \(fmt(c.y))), clearance r \(fmt(r + gap)) drawing units")
