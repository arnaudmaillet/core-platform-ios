// Builds core.message{,.fill,.badge,.badge.fill} (#2643): the owner's speech
// bubble, one ellipse with a soft point centred under it and one rounded
// "fold" stroke inside, the Messages glyph (the owner's revised drawing,
// 2026-12-02: the first one had three dots, `previous/`; the outline's point
// is solid ink since the owner's second edit). Nothing to trace:
// the owner's two SVGs are vectors on a 64 grid, taken as they are (as the
// house's were, #2617). Read at run time from this folder.
// usage: ../../../owner-trace/run.sh gen-message.swift <template-head.svg> <Symbols.xcassets> <previews dir> [badge: set|clear]
//   env SCALE (template units per drawing unit), RING (the ring's and the
//   fold's weight in drawing units; when unset, the tab bar's 7.5 template
//   units for core.tab.message and the set's 6.4 for every other name; the
//   owner's 5 for the board), NAME (the symbols' base name, core.message by
//   default: outline and fill only; core.tab.message, the main tab bar's, also
//   writes the two badged faces; the board renders the other placement and
//   the owner's weight under other names)
let args = CommandLine.arguments
let headPath = args[1], outDir = args[2], previewDir = args[3]
let badgeMode = args.count > 4 ? args[4] : "set"
let env = ProcessInfo.processInfo.environment

// MARK: - The owner's paths

// message-trait-pli-contour.svg (the outline): [0] one even-odd path, the
// bubble's outer edge (an ellipse, rx 26.4, ry 20.9, centre (32, 30.114),
// with a soft point centred under it, its tip an arc of r 5.186) and the
// inner edge, a plain ellipse (21.4 × 15.9, a 5-unit ring; no notch, so the
// point is solid ink); [1] the fold, an elliptical arc (rx 10.5, ry 5) from
// (24.241, 33.483) to (39.759, 33.483), stroked at 5 with round caps.
// message-trait-pli.svg (the fill): the same outer edge, the same fold
// knocked out through a mask.
let lineParts = subpaths(svgPath(paths(in: "message-trait-pli-contour.svg")[0]))
let solid = paths(in: "message-trait-pli.svg")
precondition(lineParts.count == 2 && solid.count == 2, "the owner's files changed shape")
let outer = lineParts[0]
let ownerInner = lineParts[1]
let foldLine = svgPath(paths(in: "message-trait-pli-contour.svg")[1])
/// The owner's weight for the ring and the fold alike (both files: 5).
let ownerRing: CGFloat = 5
// Both files share the outer edge and the fold, so the outline and the fill
// share a box.
print("the fill against the outline: outer edge \(fmt(area(svgPath(solid[0]).symmetricDifference(outer)))) u² apart, fold \(fmt(area(stroked(svgPath(solid[1]), 5).symmetricDifference(stroked(foldLine, 5))))) u² apart")

// MARK: - The set's weight and size

/// Template units per drawing unit: the bubble stands within the size guards
/// (AppSymbolSizeTests against the system's `message`, TabGlyphTests against
/// Home, TabFacesTests against the gear).
let scale: CGFloat = Double(env["SCALE"] ?? "") ?? 1.7
/// The symbols' base name: `core.message`, drawn everywhere but the main tab
/// bar, or `core.tab.message`, the tab bar's.
let name = env["NAME"] ?? "core.message"
let isTabBars = name == "core.tab.message"
/// The ring takes the set's 6.4 units, as every glyph beside it (the owner,
/// 2026-12-07, #2777), and 7.5 in the main tab bar, beside the house (the
/// owner, 2026-12-03, #2693), unless the board asks for the owner's 5. The
/// fold takes the ring's weight, as in the drawing.
let ring: CGFloat = Double(env["RING"] ?? "") ?? (isTabBars ? 7.5 : 6.4) / scale

/// The fold at a weight: the owner's centre line, round caps.
func foldFace(ring w: CGFloat) -> CGPath { stroked(foldLine, w) }
/// The owner's inner ellipse (its box) and its radii grown by `d`: still a
/// plain ellipse, built as the owner built theirs (the outer radii less the
/// ring), so the ring is `w` wide at the axes as the owner's 5 was.
func innerEllipse(grownBy d: CGFloat) -> CGPath {
    CGPath(ellipseIn: ownerInner.boundingBoxOfPath.insetBy(dx: -d, dy: -d), transform: nil)
}
/// The ring at a weight: the owner's outer edge kept, the owner's inner
/// ellipse grown (or shrunk) by the difference; the point stays solid.
func ringFace(ring w: CGFloat) -> CGPath { outer.subtracting(innerEllipse(grownBy: ownerRing - w)) }
/// The outline: the ring and the fold, solid. At 5 it is the owner's file.
func outlineFace(ring w: CGFloat) -> CGPath { ringFace(ring: w).union(foldFace(ring: w)) }
/// The filled bubble, from the outline's geometry: its outer edge, so
/// selecting the tab never moves or resizes the bubble, with the fold
/// knocked out where the outline draws it.
func filledFace(ring w: CGFloat) -> CGPath { silhouette(ringFace(ring: w)).subtracting(foldFace(ring: w)) }

// At the owner's own weight the rebuilt faces are the owner's files.
let ownerOutline = outer.subtracting(ownerInner).union(stroked(foldLine, ownerRing))
let ownerFilled = svgPath(solid[0]).subtracting(stroked(svgPath(solid[1]), ownerRing))
print("at the owner's weight, rebuilt vs drawn: outline \(fmt(area(outlineFace(ring: ownerRing).symmetricDifference(ownerOutline)))) u² of \(fmt(area(ownerOutline))), fill \(fmt(area(filledFace(ring: ownerRing).symmetricDifference(ownerFilled)))) u² of \(fmt(area(ownerFilled)))")

let outline = outlineFace(ring: ring)
let filled = filledFace(ring: ring)
let fold = foldFace(ring: ring)

let box = outline.boundingBoxOfPath
print("scale \(fmt(scale)): ring and fold \(fmt(ring)) drawing units (\(fmt(ring * scale)) template units; the owner's 5); bubble \(fmt(box.width * scale)) × \(fmt(box.height * scale)) units")

// MARK: - The badge
//
// The set's final size and gap (r 11.6, gap 4.27 units), on the bubble's 45°
// point: where the outer ellipse's normal points up and to the right. `set`:
// on the ring's centre line there, as the other tabs put theirs on their
// corner; the clearance cuts the ring. `clear`: pushed out along the same
// normal until the clearance only touches the outer edge, so the ring stays
// whole and the badged glyph grows past the bubble's box.
let ellipseCentre = CGPoint(x: 32, y: 30.114), ra: CGFloat = 26.4, rb: CGFloat = 20.9
let t = 1 / (ra * ra + rb * rb).squareRoot()
let edge45 = CGPoint(x: ellipseCentre.x + ra * ra * t, y: ellipseCentre.y - rb * rb * t)
let normal = CGPoint(x: sqrt(0.5), y: -sqrt(0.5))
let r: CGFloat = 11.6 / scale, gap: CGFloat = 32.0 / 3 * 0.4 / scale
let along: CGFloat = badgeMode == "set" ? -ring / 2 : gap + r
let c = CGPoint(x: edge45.x + along * normal.x, y: edge45.y + along * normal.y)
/// Every convex corner rounded to `k` (an opening: shrunk, then grown).
func rounded(_ a: CGPath, _ k: CGFloat) -> CGPath { offset(offset(a, -k), k) }
/// Cuts the clearance, then rounds the cut's ends only near the badge.
func cut(_ a: CGPath, _ k: CGFloat) -> CGPath {
    let opened = a.subtracting(circle(c, r + gap))
    let near = circle(c, r + gap + 3 * k)
    return opened.subtracting(near).union(rounded(opened, k).intersection(near))
}
// The clearance never touches the fold: the gap between them, measured by
// growing the clearance until it meets the fold's ink.
let foldClear: CGFloat = {
    var lo: CGFloat = 0, hi: CGFloat = 40
    for _ in 0..<30 {
        let mid = (lo + hi) / 2
        if area(circle(c, r + gap + mid).intersection(fold)) > 1e-6 { hi = mid } else { lo = mid }
    }
    return lo
}()
precondition(foldClear > 0.5, "the badge's clearance touches the fold")

print("control points past the ink: outline \(fmt(outline.boundingBox.width - box.width)) × \(fmt(outline.boundingBox.height - box.height)) drawing units before the split, \(fmt(splitAtExtremes(outline).boundingBox.width - box.width)) × \(fmt(splitAtExtremes(outline).boundingBox.height - box.height)) after")
/// Every face's curves split at their extremes (`splitAtExtremes`), so the
/// compiled image is the ink's size and the plain and badged faces share it.
func layer(_ p: CGPath, _ cls: String, _ preview: CGColor) -> Layer { Layer(path: splitAtExtremes(p), cls: cls, preview: preview) }

let w = TemplateWriter(headPath: headPath, outDir: outDir, previewDir: previewDir, scale: scale, box: box)
w.write(name, [layer(outline, primaryClass, ink)])
w.write("\(name).fill", [layer(filled, primaryClass, ink)])
// Only the tab bar's bubble wears the unread badge (`TabGlyph`): the plain
// bubble writes no badged faces, unless the board asks for them by name.
if name != "core.message" {
    // The clearance is cut from the bubble alone and the fold put back (or
    // knocked out) after, so the cut's rounding never reaches the fold.
    w.write("\(name).badge", [
        layer(cut(ringFace(ring: ring), ring * 0.47).union(fold), primaryClass, ink),
        layer(circle(c, r), badgeClass, red),
    ])
    w.write("\(name).badge.fill", [
        layer(cut(silhouette(ringFace(ring: ring)), ring / 2).subtracting(fold), primaryClass, ink),
        layer(circle(c, r), badgeClass, red),
    ])
    // For the animated tab (#3179): what the unread badge takes off the
    // filled bubble, its clearance and the rounding of the cut's ends, which
    // stays put while the bubble moves under it.
    if let dir = env["GRID"] {
        let worn = cut(silhouette(ringFace(ring: ring)), ring / 2).subtracting(fold)
        let taken = filled.subtracting(worn).union(circle(c, r + gap))
        w.writeGrid("\(name).badge.cut", [layer(taken, primaryClass, ink), layer(circle(c, r), badgeClass, red)], to: dir)
    }
}
print("badge \(badgeMode): centre (\(fmt(c.x)), \(fmt(c.y))), clearance r \(fmt(r + gap)) drawing units, \(fmt(foldClear)) clear of the fold")
