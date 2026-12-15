// The board of the owner's lots (#2954, `previews/lots-overview.png`), from
// the compiled catalogue (`owner-trace/compile.sh`): every lot glyph at 22 pt,
// outline then fill, light above and dark below, with its name.
// usage: swift render-lots.swift <dir holding c.bundle> <out.png> <manifest.json>
import AppKit
let a = CommandLine.arguments
let bundle = Bundle(path: "\(a[1])/c.bundle")!
let manifest = try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: a[3]))) as! [String: Any]
let names = (manifest["glyphs"] as! [[String: Any]]).filter { $0["lot"] != nil }.map { $0["symbol"] as! String }
func glyph(_ n: String, _ ink: NSColor) -> NSImage? {
    guard let b = NSImage(symbolName: n, bundle: bundle, variableValue: 1)?.withSymbolConfiguration(.init(pointSize: 22, weight: .regular)) else { return nil }
    return NSImage(size: b.size, flipped: false) { r in b.draw(in: r); ink.setFill(); r.fill(using: .sourceAtop); return true }
}
let cols = 12, cw: CGFloat = 120, ch: CGFloat = 62
let rowsN = (names.count + cols - 1) / cols
let half = CGFloat(rowsN) * ch + 30
let W = CGFloat(cols) * cw + 20, H = 2 * half + 30
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W*2), pixelsHigh: Int(H*2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: W, height: H)
NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSColor.white.setFill(); NSRect(x: 0, y: half, width: W, height: H - half).fill()
NSColor(white: 0.07, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: W, height: half).fill()
("#2954: the owner's \(names.count) new glyphs at 22 pt — outline, then fill; light above, dark below. Rendered from the compiled Symbols.xcassets." as NSString).draw(at: NSPoint(x: 10, y: H - 22), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 12)])
for (dark, top) in [(false, H - 30), (true, half - 10)] {
    let ink: NSColor = dark ? .white : .black
    for (i, n) in names.enumerated() {
        let x = 10 + CGFloat(i % cols) * cw, y = top - CGFloat(i / cols + 1) * ch
        for (j, face) in [n, n + ".fill"].enumerated() {
            if let g = glyph(face, ink) { g.draw(at: NSPoint(x: x + 18 + CGFloat(j) * 44 + (36 - g.size.width) / 2, y: y + 18 + (34 - g.size.height) / 2), from: .zero, operation: .sourceOver, fraction: 1) }
        }
        (n.replacingOccurrences(of: "core.", with: "") as NSString).draw(at: NSPoint(x: x + 4, y: y + 3), withAttributes: [.font: NSFont.systemFont(ofSize: 8), .foregroundColor: dark ? NSColor.lightGray : NSColor.darkGray])
    }
}
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
