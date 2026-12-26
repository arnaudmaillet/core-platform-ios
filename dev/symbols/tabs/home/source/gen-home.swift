// Builds core.home{,.fill,.badge,.badge.fill} (#2617): the owner's house
// crossed by a road with a side street, the Home tab's glyph. Nothing to
// trace: the owner's two SVGs are vectors on a 64 grid, taken as they are
// (as the magnifier's was, #2456). Read at run time from this folder.
// usage: ../../../owner-trace/run.sh gen-home.swift <template-head.svg> <Symbols.xcassets> <previews dir> [badge: corner|set|clear]
//   env SCALE (template units per drawing unit), ROAD (road weight / wall weight),
//   NAME (the symbols' base name, core.home; the board renders `set` as core.home.set)
let args = CommandLine.arguments
let headPath = args[1], outDir = args[2], previewDir = args[3]
let badgeMode = args.count > 4 ? args[4] : "corner"
let env = ProcessInfo.processInfo.environment

// MARK: - The owner's paths

// `svgPath` and `paths(in:)` are the shared reader's (owner-trace).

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
/// The wall takes 7.5 units, a main tab bar glyph's (the owner, 2026-12-03,
/// #2693: the set's other glyphs are 6.4).
let sw: CGFloat = 7.5 / scale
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
// The set's final size and gap (core.chats.badge: r 11.6, gap 4.27 units).
// `corner` (the owner, 2026-12-26, #3165): in the top right corner of the
// house's own box, as the bell's, cut into the shoulder: the badged glyph is
// the plain one's size, so the house stays in the middle. The two others are
// on the 45° ray of the roof's right shoulder (its arc: centre (45.5, 25.2),
// r 8, in accueil-route-rue.svg). `set`: on the shoulder's centre line.
// `clear`: pushed out along the same ray until the clearance only touches the
// wall's outer edge, so the roof keeps its shoulder and the box grows.
let shoulder = CGPoint(x: 45.5, y: 25.2), shoulderR: CGFloat = 8
let r: CGFloat = 11.6 / scale, gap: CGFloat = 32.0 / 3 * 0.4 / scale
let along: CGFloat = badgeMode == "set" ? shoulderR : shoulderR + sw / 2 + gap + r
let c = badgeMode == "corner"
    ? CGPoint(x: box.maxX - r, y: box.minY + r)
    : CGPoint(x: shoulder.x + along * sqrt(0.5), y: shoulder.y - along * sqrt(0.5))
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
