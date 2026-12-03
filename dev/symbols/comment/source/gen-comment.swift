// Builds core.comment and core.comment.fill (#2674): the owner's speech
// bubble with two lines inside, the comment glyph. A soft squircle with a
// small tail under it, left of centre; one long line and one shorter one.
// Nothing to trace: the owner's two SVGs are vectors on a 64 grid, taken as
// they are (as the house's, #2617, and the Messages bubble's, #2643). Read at
// run time from this folder.
// usage: ../../owner-trace/run.sh gen-comment.swift <template-head.svg> <Symbols.xcassets> <previews dir>
//   env SCALE (template units per drawing unit), RING (the ring's and the
//   lines' weight in drawing units; the set's 6.4 template units when unset,
//   the owner's 5 for the board), NAME (the symbols' base name,
//   core.comment; the board renders the owner's weight under another name)
let args = CommandLine.arguments
let headPath = args[1], outDir = args[2], previewDir = args[3]
let env = ProcessInfo.processInfo.environment

// MARK: - The owner's paths

// commentaire-a-lignes.svg (the outline): [0] one even-odd path, the
// bubble's outer edge (a squircle of arcs, with the tail at the bottom
// between x ≈ 16 and 36) and its inner edge, the same squircle 5 units in,
// with no notch for the tail, so the tail is solid ink; [1] the two lines,
// `M21 25H43M21 35H35`, stroked at 5 with round caps.
// commentaire-a-lignes-plein.svg (the fill): the same outer edge, the same
// lines knocked out through a mask.
let outlineFile = "commentaire-a-lignes.svg", fillFile = "commentaire-a-lignes-plein.svg"
let lineParts = subpaths(svgPath(paths(in: outlineFile)[0]))
let solid = paths(in: fillFile)
precondition(lineParts.count == 2 && solid.count == 2, "the owner's files changed shape")
let outer = lineParts[0]
let ownerInner = lineParts[1]
let linesCentre = svgPath(paths(in: outlineFile)[1])
/// The owner's weight for the ring and the lines alike (both files: 5).
let ownerRing: CGFloat = 5
// Both files share the outer edge and the lines, so the outline and the fill
// share a box.
print("the fill against the outline: outer edge \(fmt(area(svgPath(solid[0]).symmetricDifference(outer)))) u² apart, lines \(fmt(area(stroked(svgPath(solid[1]), 5).symmetricDifference(stroked(linesCentre, 5))))) u² apart")

// MARK: - The set's weight and size

/// Template units per drawing unit: the bubble stands as tall as the
/// system's `ellipsis.message` at 12 pt semibold, as today's comment glyph
/// does (AppSymbolTests' size pairs), so a swap never grows the line it sits
/// on.
let scale: CGFloat = Double(env["SCALE"] ?? "") ?? 1.7
/// The ring takes the set's 6.4 units (as the owner's family, #2693), the
/// owner's choice (2026-12-02): thinner than the drawing's 5 at this scale.
/// The lines take the ring's weight, as in the drawing.
let ring: CGFloat = Double(env["RING"] ?? "") ?? 6.4 / scale

/// The lines at a weight: the owner's centre lines, round caps.
func linesFace(ring w: CGFloat) -> CGPath { stroked(linesCentre, w) }
/// The ring at a weight: the owner's outer edge kept, the owner's inner
/// squircle grown by the difference all round, so the ring is `w` wide
/// everywhere the owner's was 5, and the tail, which the inner edge never
/// enters, stays solid ink (the owner's choice, 2026-12-02).
func ringFace(ring w: CGFloat) -> CGPath { outer.subtracting(offset(ownerInner, ownerRing - w)) }
/// The outline: the ring and the lines. At 5 it is the owner's file.
func outlineFace(ring w: CGFloat) -> CGPath { ringFace(ring: w).union(linesFace(ring: w)) }
/// The filled bubble, from the outline's geometry: its outer edge, so a swap
/// never moves or resizes the bubble, with the lines knocked out where the
/// outline draws them.
func filledFace(ring w: CGFloat) -> CGPath { silhouette(ringFace(ring: w)).subtracting(linesFace(ring: w)) }

// At the owner's own weight the rebuilt faces are the owner's files.
let ownerOutline = outer.subtracting(ownerInner).union(stroked(linesCentre, ownerRing))
let ownerFilled = svgPath(solid[0]).subtracting(stroked(svgPath(solid[1]), ownerRing))
print("at the owner's weight, rebuilt vs drawn: outline \(fmt(area(outlineFace(ring: ownerRing).symmetricDifference(ownerOutline)))) u² of \(fmt(area(ownerOutline))), fill \(fmt(area(filledFace(ring: ownerRing).symmetricDifference(ownerFilled)))) u² of \(fmt(area(ownerFilled)))")

let outline = outlineFace(ring: ring)
let filled = filledFace(ring: ring)

let box = outline.boundingBoxOfPath
print("scale \(fmt(scale)): ring and lines \(fmt(ring)) drawing units (\(fmt(ring * scale)) template units; the owner's 5 is \(fmt(5 * scale))); bubble \(fmt(box.width * scale)) × \(fmt(box.height * scale)) units")
print("control points past the ink: outline \(fmt(outline.boundingBox.width - box.width)) × \(fmt(outline.boundingBox.height - box.height)) drawing units before the split, \(fmt(splitAtExtremes(outline).boundingBox.width - box.width)) × \(fmt(splitAtExtremes(outline).boundingBox.height - box.height)) after")

/// Every face's curves split at their extremes (`splitAtExtremes`), so the
/// compiled image is the ink's size and both faces share it.
func layer(_ p: CGPath) -> Layer { Layer(path: splitAtExtremes(p), cls: primaryClass, preview: ink) }

let name = env["NAME"] ?? "core.comment"
let w = TemplateWriter(headPath: headPath, outDir: outDir, previewDir: previewDir, scale: scale, box: box)
w.write(name, [layer(outline)])
w.write("\(name).fill", [layer(filled)])
