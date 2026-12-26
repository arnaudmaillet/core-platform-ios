// The Home glyph's board (#2617), from compiled catalogues (owner-trace/compile.sh):
// the owner's preview beside the four symbols; the badge's two placements,
// large and at the bar's 17 pt; and the bar row [ Home · Messages · Profile ]
// at 17 pt, light and dark, Home selected and not.
// usage: swift render-board.swift <dir with c.bundle> <accueil-apercu.png> <out.png>
//   The catalogue holds the shipped symbols and the `set` placement's badges as
//   core.home.set.badge{,.fill} (gen-home.swift with NAME=core.home.set): one
//   bundle, since two preview bundles share one identifier and AppKit reads the first.
import AppKit

let args = CommandLine.arguments
let shipped = Bundle(path: "\(args[1])/c.bundle")!
let ownerPreview = NSImage(contentsOfFile: args[2])!
let outFile = args[3]

let pink = NSColor(srgbRed: 1, green: 0x4A / 255.0, blue: 0x8D / 255.0, alpha: 1)
/// TabGlyph.symbolConfiguration: 17 pt, scale large.
let bar = NSImage.SymbolConfiguration(pointSize: 17, weight: .regular, scale: .large)

func symbol(_ name: String, _ cfg: NSImage.SymbolConfiguration, ink: NSColor) -> NSImage? {
    let c = cfg.applying(NSImage.SymbolConfiguration(paletteColors: [ink, pink]))
    if name.hasPrefix("sys:") {
        return NSImage(systemSymbolName: String(name.dropFirst(4)), accessibilityDescription: nil)?.withSymbolConfiguration(c)
    }
    return NSImage(symbolName: name, bundle: shipped, variableValue: 1)?.withSymbolConfiguration(c)
}
func text(_ s: String, _ p: NSPoint, _ col: NSColor, _ size: CGFloat = 11, weight: NSFont.Weight = .regular, centred: Bool = false) {
    let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: col]
    let w = centred ? (s as NSString).size(withAttributes: attrs).width : 0
    (s as NSString).draw(at: NSPoint(x: p.x - w / 2, y: p.y), withAttributes: attrs)
}

let width: CGFloat = 1180, height: CGFloat = 1240
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width * 3), pixelsHigh: Int(height * 3), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: width, height: height)
NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSColor.white.setFill(); NSRect(x: 0, y: 0, width: width, height: height).fill()
var top = height - 40
text("core.home (#2617): the owner's house, the Home tab's glyph", NSPoint(x: 24, y: top), .black, 18, weight: .semibold)

// MARK: 1. The owner's preview beside the four symbols
top -= 30
text("1. The owner's preview (accueil-apercu.png)  ·  the four symbols, 80 pt", NSPoint(x: 24, y: top), .darkGray, 12, weight: .medium)
let previewH: CGFloat = 300
top -= previewH + 10
ownerPreview.draw(in: NSRect(x: 24, y: top, width: previewH * 1.5, height: previewH))
let four = ["core.home", "core.home.fill", "core.home.badge", "core.home.badge.fill"]
for (i, n) in four.enumerated() {
    let x = 520 + CGFloat(i % 2) * 300, y = top + (i < 2 ? 160 : 10)
    if let img = symbol(n, NSImage.SymbolConfiguration(pointSize: 80, weight: .regular), ink: .black) {
        img.draw(at: NSPoint(x: x, y: y + 20), from: .zero, operation: .sourceOver, fraction: 1)
    }
    text(n, NSPoint(x: x, y: y), .gray, 10)
}

// MARK: 2. The badge's placements
top -= 34
text("2. The badge: `corner` (in the house's own box, cut into the shoulder) and `clear` (pushed out until its gap only touches the wall). Shipped: corner.",
     NSPoint(x: 24, y: top), .darkGray, 12, weight: .medium)
top -= 210
for (j, (label, base)) in [("clear", "core.home.clear"), ("corner (shipped)", "core.home")].enumerated() {
    let x0 = 24 + CGFloat(j) * 580
    text(label, NSPoint(x: x0, y: top + 186), .black, 12, weight: .semibold)
    for (k, n) in ["\(base).badge", "\(base).badge.fill"].enumerated() {
        if let img = symbol(n, NSImage.SymbolConfiguration(pointSize: 72, weight: .regular), ink: .black) {
            img.draw(at: NSPoint(x: x0 + CGFloat(k) * 150, y: top + 60), from: .zero, operation: .sourceOver, fraction: 1)
        }
    }
    // At the bar's size, light and dark.
    for (d, dark) in [false, true].enumerated() {
        let sx = x0 + 320 + CGFloat(d) * 120
        (dark ? NSColor(white: 0.07, alpha: 1) : NSColor(white: 0.95, alpha: 1)).setFill()
        NSBezierPath(roundedRect: NSRect(x: sx, y: top + 40, width: 110, height: 120), xRadius: 18, yRadius: 18).fill()
        for (k, n) in ["\(base).badge", "\(base).badge.fill"].enumerated() {
            if let img = symbol(n, bar, ink: dark ? .white : .black) {
                img.draw(at: NSPoint(x: sx + 55 - img.size.width / 2, y: top + 110 - CGFloat(k) * 52), from: .zero, operation: .sourceOver, fraction: 1)
            }
        }
    }
    text("72 pt", NSPoint(x: x0, y: top + 40), .gray, 10)
    text("17 pt (the bar's)", NSPoint(x: x0 + 320, y: top + 24), .gray, 10)
}

// MARK: 3. The bar row
top -= 40
text("3. The bar at 17 pt: [ Home · Messages · Profile ], light and dark, Home selected and not (one box per tab: the plain glyph in its badge variant's box, as TabGlyph draws it)",
     NSPoint(x: 24, y: top), .darkGray, 12, weight: .medium)

/// A tab's face as the shell draws it: the plain glyph in the badge
/// variant's box, bottom-left on the box's (TabGlyph.draw), or a system pair
/// in one box (TabFaces.system).
func face(_ glyph: String, selected: Bool, ink: NSColor) -> (NSImage, NSSize)? {
    if glyph.hasPrefix("sys:") {
        guard let line = symbol(glyph, bar, ink: ink), let solid = symbol(glyph + ".fill", bar, ink: ink) else { return nil }
        return (selected ? solid : line, NSSize(width: max(line.size.width, solid.size.width), height: max(line.size.height, solid.size.height)))
    }
    let name = selected ? glyph + ".fill" : glyph
    let boxName = selected ? glyph + ".badge.fill" : glyph + ".badge"
    guard let img = symbol(name, bar, ink: ink), let box = symbol(boxName, bar, ink: ink) else { return nil }
    return (img, box.size)
}
let tabs: [(String, String)] = [("Home", "core.home"), ("Messages", "core.tab.message"), ("Profile", "sys:person.crop.circle")]
for dark in [false, true] {
    for homeSelected in [true, false] {
        top -= 120
        let ground = dark ? NSColor.black : NSColor.white
        ground.setFill(); NSRect(x: 0, y: top, width: width, height: 116).fill()
        let ink: NSColor = dark ? .white : .black
        text("\(dark ? "dark" : "light") · \(homeSelected ? "Home selected" : "Messages selected")",
             NSPoint(x: 24, y: top + 52), dark ? .lightGray : .darkGray, 11)
        // The bubble: one centred capsule, three items.
        let bubble = NSRect(x: width / 2 - 165, y: top + 18, width: 330, height: 80)
        (dark ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.97, alpha: 1)).setFill()
        NSBezierPath(roundedRect: bubble, xRadius: 40, yRadius: 40).fill()
        (dark ? NSColor(white: 0.3, alpha: 1) : NSColor(white: 0.85, alpha: 1)).setStroke()
        NSBezierPath(roundedRect: bubble, xRadius: 40, yRadius: 40).stroke()
        for (i, (label, glyph)) in tabs.enumerated() {
            let selected = homeSelected ? i == 0 : i == 1
            let cx = bubble.minX + 55 + CGFloat(i) * 110
            if selected {
                (dark ? NSColor(white: 0.28, alpha: 1) : NSColor(white: 0.88, alpha: 1)).setFill()
                NSBezierPath(roundedRect: NSRect(x: cx - 50, y: bubble.minY + 6, width: 100, height: 68), xRadius: 34, yRadius: 34).fill()
            }
            guard let (img, box) = face(glyph, selected: selected, ink: ink) else { continue }
            let boxOrigin = NSPoint(x: cx - box.width / 2, y: bubble.minY + 32)
            img.draw(at: boxOrigin, from: .zero, operation: .sourceOver, fraction: 1)
            text(label, NSPoint(x: cx, y: bubble.minY + 12), ink, 10, weight: .medium, centred: true)
        }
        // The Home tab at the same size beside the bar, for a closer look.
        if let (img, _) = face("core.home", selected: homeSelected, ink: ink) {
            let zoom: CGFloat = 2.5
            img.draw(in: NSRect(x: width - 140, y: top + 22, width: img.size.width * zoom, height: img.size.height * zoom))
            text("Home ×2.5", NSPoint(x: width - 140, y: top + 6), dark ? .lightGray : .darkGray, 9)
        }
    }
}
text("Rendered from the compiled catalogues (actool) by dev/symbols/tabs/home/source/render-board.swift. The bubble approximates the bar; the simulator captures show the real one. Profile shows the placeholder a member without an avatar sees.",
     NSPoint(x: 24, y: 10), .darkGray, 9)
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outFile))
print("wrote \(outFile)")
