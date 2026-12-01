// Builds core.friends.fill and core.friends (#2603): the owner's two people,
// traced from their 64 px filled drawing; the outline is derived.
// usage: ../../owner-trace/run.sh gen-friends.swift <template-head.svg> <Symbols.xcassets> <previews dir>
let args = CommandLine.arguments
let headPath = args[1], outDir = args[2], previewDir = args[3]

let drawing = Raster(png: "friends-fill-owner.png")

/// Template units per drawing pixel: as tall as the system's `person.2.fill`
/// (AppSymbolSizeTests, within 8 %).
let scale: CGFloat = Double(ProcessInfo.processInfo.environment["SCALE"] ?? "") ?? 1.6
let sw: CGFloat = 6.4 / scale

/// The drawing's four parts (ink 58 × 46 px at (2, 10)): the front person's
/// head and shoulders at the bottom left, the other's at the top right, each
/// apart from the next by a clear gap.
let traced = trace(drawing, sigma: 0.6)
let parts = subpaths(traced).filter { area($0) > 4 }
precondition(parts.count == 4, "expected four parts, found \(parts.count)")
let byArea = parts.sorted { area($0) < area($1) }
let heads = byArea.prefix(2).sorted { $0.boundingBoxOfPath.midX < $1.boundingBoxOfPath.midX }
let bodies = byArea.suffix(2).sorted { $0.boundingBoxOfPath.midX < $1.boundingBoxOfPath.midX }

/// The heads are round: each becomes a true circle on its trace's centre,
/// of the trace's own area.
func roundHead(_ p: CGPath) -> CGPath {
    let b = p.boundingBoxOfPath
    return circle(pt(b.midX, b.midY), CGFloat(sqrt(area(p) / Double.pi)))
}
let frontHead = roundHead(heads[0])
let backHead = roundHead(heads[1])

/// The front shoulders are an even oval: the drawing's ink there, averaged
/// with its mirror image about the oval's own middle, then traced.
let frontBox = bodies[0].boundingBoxOfPath
let frontReach = offset(bodies[0], 1)
let frontInk = drawing.masked { frontReach.contains($0) }
let frontBody = subpaths(trace(frontInk.mirrored(axis: Double(frontBox.midX)), sigma: 0.6))
    .max { area($0) < area($1) }!

/// The gap between the two shoulders, measured on the drawing's trace: the
/// least growth of the front oval that touches the other's shoulders.
var gap: CGFloat = 0.2
while gap < 8, area(bodies[1].intersection(offset(bodies[0], gap))) < 0.05 { gap += 0.05 }
/// The back shoulders as drawn, their cut made exact: everything closer to
/// the front oval than the drawing's gap is cleared, so the gap is even.
let backBody = bodies[1].subtracting(offset(frontBody, gap))

let filled = joined([frontHead, backHead, frontBody] + subpaths(backBody).filter { area($0) > 1 })

/// The outline, derived from the fill as the megaphone's (#2415): each part
/// outlined inward at the set's stroke.
let inner = joined(subpaths(offset(filled, -sw)).filter { area($0) > 4 })
let outline = filled.subtracting(inner)

/// The ink's centre of mass, placed on the cap height's middle: the box the
/// writer centres is the ink's height around it.
let box = filled.boundingBoxOfPath
let centroid = drawing.centroid
let placedBox = CGRect(x: box.minX, y: centroid.y - box.height / 2, width: box.width, height: box.height)
print("ink \(fmt(box.width)) × \(fmt(box.height)) px at (\(fmt(box.minX)), \(fmt(box.minY))); centre of mass y \(fmt(centroid.y)) vs box middle \(fmt(box.midY))")
print("heads r \(fmt(frontHead.boundingBoxOfPath.width / 2)) / \(fmt(backHead.boundingBoxOfPath.width / 2)) px; shoulders' gap \(fmt(gap)) px; stroke \(fmt(sw)) px")

let w = TemplateWriter(headPath: headPath, outDir: outDir, previewDir: previewDir, scale: scale, box: placedBox)
w.write("core.friends.fill", [Layer(path: filled, cls: primaryClass, preview: ink)])
w.write("core.friends", [Layer(path: outline, cls: primaryClass, preview: ink)])
overlay(drawing, [filled], to: "\(previewDir)/traced-over-fill.png")
overlay(drawing, [outline], to: "\(previewDir)/derived-outline-over-drawing.png")
