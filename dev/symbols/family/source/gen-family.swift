// Builds the owner's icon family (#2693, `icones-famille`): each glyph from
// the owner's two SVGs (outline, `-plein` fill), taken as drawn (`ink(of:)`),
// placed in the set's template and sized to the glyph it replaces.
// usage: ../../owner-trace/run.sh gen-family.swift <template-head.svg> <Symbols.xcassets> <dev/symbols> [names…]
//   Each glyph's two SVGs are in <dev/symbols>/<folder>/source, its previews
//   go to <dev/symbols>/<folder>/previews.
//   env WEIGHT: "set" (default) brings the drawn stroke (5 on the 64 grid)
//   to the set's 6.4 template units; "drawn" keeps the owner's 5.
//   env SUFFIX: appended to every symbol's name (the board's variants).
//   env STROKE: the set's stroke in template units (6.4 when unset), for a
//   board's variants.
let args = CommandLine.arguments
let headPath = args[1], outDir = args[2], root = args[3]
let only = Set(args.dropFirst(4))
let env = ProcessInfo.processInfo.environment
let setWeight = (env["WEIGHT"] ?? "set") == "set"
let suffix = env["SUFFIX"] ?? ""

/// A glyph: its folder, the owner's file, the symbol it becomes, and its ink
/// height in template units: the glyph it replaces had it, sized to the
/// system's (`AppSymbolTests`' pairs), or the system glyph's own for a new
/// symbol (× 0.6647 units per point at 100 pt). Read from `../manifest.json`,
/// the family's one list, so a run never reads its own output.
struct Glyph {
    let folder: String; let file: String; let name: String; let height: CGFloat
    var source: String { "\(root)/\(folder)/source" }
    var previews: String { "\(root)/\(folder)/previews" }
}
let manifest = try! JSONSerialization.jsonObject(
    with: Data(contentsOf: URL(fileURLWithPath: "\(root)/family/manifest.json"))
) as! [String: Any]
let family: [Glyph] = (manifest["glyphs"] as! [[String: Any]]).map {
    Glyph(folder: $0["folder"] as! String, file: $0["file"] as! String, name: $0["symbol"] as! String,
          height: CGFloat(($0["height"] as! NSNumber).doubleValue))
}

/// The set's stroke, 6.4 template units (the owner's choice on the device,
/// 2026-12-03, after trying 7.5: only the main tab bar's two glyphs keep it),
/// against the owner's 5 drawing units.
let drawnStroke: CGFloat = 5
let setStroke: CGFloat = Double(env["STROKE"] ?? "").map { CGFloat($0) } ?? 6.4

/// The glyphs drawn as filled shapes rather than strokes (the bell: its
/// ring is a filled band with a hairline): their weight is measured on the
/// drawing and brought to the set's all round (`setStroke`), the fill shrunk
/// by the same amount so it keeps the outline's box.
let filledShapes: Set<String> = ["core.bell"]

/// The owner's newer files (#2894) are filled outlines of strokes drawn at
/// their 5 (`lisse.py` in their folder's `sources/`): no stroke is left to
/// weigh, so their ink is thinned all round as the pencils' is.
let filledOutlines: Set<String> = [
    "core.heart", "core.friends", "core.megaphone", "core.login", "core.logout", "core.signup",
    // Settings' sixteen (#2894, part C).
    "core.account", "core.key", "core.family", "core.wallet", "core.target", "core.shield.check", "core.eye",
    "core.activity", "core.playback", "core.display", "core.photo.comment", "core.globe", "core.storage",
    "core.battery", "core.help", "core.legal",
]

/// The glyphs whose weight is not their strokes': a solid shape with a groove
/// cut through it by a stroke (the pencils of Edit and Compose), a ring drawn
/// as one filled band (the emote), a stroke beside solids (the timer). Scaling
/// their strokes would thin the grooves and fatten the glyph. The owner's ink,
/// as drawn at their 5, is thinned instead, all round, by the gap between
/// that 5 and the set's stroke, so every band of it reads the set's weight
/// (the owner on the device, 2026-12-03: the pencils read heavier than the
/// rest). The fill is thinned by the same amount and keeps the outline's box.
let thinnedInk = Set(["core.edit", "core.compose", "core.emote", "core.timer"])
    .union(filledOutlines)

/// How much larger than its outline's box, in drawing units, a fill may be
/// and keep its own size (#2894): the largest the set had (the repost, 1.2).
let fillTolerance: CGFloat = 1.5

/// One glyph built: its outline, its fill, its scale and its writer.
struct Built { let outline: CGPath; let filled: CGPath; let scale: CGFloat; let writer: TemplateWriter }

func build(_ g: Glyph) -> Built {
    let target = g.height
    let outlineFile = "\(g.source)/\(g.file).svg", fillFile = "\(g.source)/\(g.file)-plein.svg"
    // The scale depends on the box and the box on the weight: a few rounds settle both.
    var scale: CGFloat = target / ink(of: outlineFile).boundingBoxOfPath.height
    var weight: CGFloat = 1
    var outline = ink(of: outlineFile), filled = ink(of: fillFile)
    for _ in 0..<5 {
        if thinnedInk.contains(g.name) {
            let delta = (setStroke / scale - drawnStroke) / 2
            outline = offset(ink(of: outlineFile), delta)
            filled = offset(ink(of: fillFile), delta)
        } else if filledShapes.contains(g.name) {
            let drawn = ink(of: outlineFile), drawnFill = ink(of: fillFile)
            // Measured on the bell alone (the first path; the clapper, a small
            // solid, would skew twice-area-over-perimeter).
            let ring = svgPath(paths(in: outlineFile)[0]).normalized(using: .evenOdd)
            let delta = (setStroke / scale - CGFloat(strokeWidth(ring))) / 2
            outline = offset(drawn, delta)
            filled = offset(drawnFill, delta)
        } else {
            weight = setWeight ? setStroke / (drawnStroke * scale) : 1
            outline = ink(of: outlineFile, weight: weight)
            filled = ink(of: fillFile, weight: weight)
        }
        scale = target / outline.boundingBoxOfPath.height
    }
    let box = outline.boundingBoxOfPath
    // A fill drawn larger than its outline's box (the edit's heavier pencil
    // and tip, #2894) is fitted into it, scaled about its middle, so an
    // off/on swap never grows the image; a hair larger (the send glyph, the
    // magnifier, the repost: 0.5 to 1.2 drawing units) keeps its own size.
    let fillBox = filled.boundingBoxOfPath
    if fillBox.width - box.width > fillTolerance || fillBox.height - box.height > fillTolerance {
        let fit = min(box.width / fillBox.width, box.height / fillBox.height)
        filled = transformed(filled, CGAffineTransform(translationX: box.midX, y: box.midY)
            .scaledBy(x: fit, y: fit).translatedBy(x: -fillBox.midX, y: -fillBox.midY))
        print("\(g.name).fill\(suffix): fitted into the outline's box, × \(fmt(fit))")
    }
    print("\(g.name)\(suffix): scale \(fmt(scale)), stroke \(fmt(CGFloat(strokeWidth(outline)) * scale)) units measured, height \(fmt(box.height * scale)) (target \(fmt(target))); fill box off by \(fmt(filled.boundingBoxOfPath.width - box.width)) × \(fmt(filled.boundingBoxOfPath.height - box.height))")
    let writer = TemplateWriter(headPath: headPath, outDir: outDir, previewDir: g.previews, scale: scale, box: box)
    return Built(outline: outline, filled: filled, scale: scale, writer: writer)
}

func layer(_ p: CGPath, _ cls: String = primaryClass, _ preview: CGColor = ink) -> Layer {
    Layer(path: splitAtExtremes(p), cls: cls, preview: preview)
}

for g in family where only.isEmpty || only.contains(g.name) {
    let b = build(g)
    let w = b.writer, sw = setStroke / b.scale
    w.write(g.name + suffix, [layer(b.outline)])
    // The repost and the magnifier had no fill: theirs is new (#2693).
    w.write(g.name + ".fill" + suffix, [layer(b.filled)])
    let box = b.outline.boundingBoxOfPath
    switch g.name {
    case "core.bell":
        // The slash (#2457's, at 45° with the set's stroke and round caps),
        // across the bell's box and inside it, caps included, so the family
        // shares one box (AppSymbolTests); the filled slash keeps the
        // system's clear band along its upper-right side (5.6 units).
        let half = min(43.2 / 2, box.width / 2 - sw / 2, box.height / 2 - sw / 2)
        let s0 = pt(box.midX - half, box.midY - half), s1 = pt(box.midX + half, box.midY + half)
        w.write("core.bell.slash" + suffix, [layer(crossed(b.outline, s0, s1, sw: sw, gap: 0))])
        w.write("core.bell.slash.fill" + suffix, [layer(crossed(b.filled, s0, s1, sw: sw, gap: 5.6 / b.scale))])
        // The badge (#2457): the map's size and gap (r 11.6, gap 4.27 units),
        // in the box's top-right corner (inside it, so the family shares one
        // box), biting the dome's shoulder as the system's bell.badge does;
        // the bell cut away round it by a clear ring, the cut ends rounded.
        // Layer 0 is the badge, as the system's bell.badge, so
        // NotificationsBell's palette holds.
        let badgeR: CGFloat = 11.6 / b.scale, badgeGap: CGFloat = 32.0 / 3 * 0.4 / b.scale
        let badgeCentre = pt(box.maxX - badgeR, box.minY + badgeR)
        let opened = b.outline.subtracting(circle(badgeCentre, badgeR + badgeGap))
        // The cut ends rounded: the cut bell opened (shrunk, then grown) by
        // 0.3 of the set's stroke; the bell's own stroke survives it.
        let badged: CGPath = { let e = offset(opened, -sw * 0.3); return offset(e, sw * 0.3) }()
        let badgeFirst = "monochrome-0 multicolor-0:systemRedColor hierarchical-0:primary SFSymbolsPreviewFF3B30"
        let bellSecond = "monochrome-1 multicolor-1:tintColor hierarchical-1:secondary SFSymbolsPreview000000"
        w.write("core.bell.badge" + suffix, [layer(circle(badgeCentre, badgeR), badgeFirst, red), layer(badged, bellSecond)])
    case "core.bookmark":
        // The slash: the bell's, as long as the box allows (#2459).
        let half = min(43.2 / 2, box.width / 2 - sw / 2, box.height / 2 - sw / 2)
        w.write("core.bookmark.slash" + suffix, [layer(crossed(b.outline, pt(box.midX - half, box.midY - half), pt(box.midX + half, box.midY + half), sw: sw, gap: 0))])
    default: break
    }
}
