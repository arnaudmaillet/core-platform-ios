// The Messages glyph's board (#2643), from a compiled catalogue (owner-trace/compile.sh):
// the owner's renders beside the four symbols; the badge's two placements,
// large and at the bar's 17 pt; the ring at the owner's weight and the set's;
// the bar row [ Home · Messages · Profile ] at 17 pt, light and dark,
// Messages selected and not, read and unread; and the glyph beside the
// comment glyph, in the bar and at the action row's size.
// usage: swift render-board.swift <dir with c.bundle> <the fill's render> <the outline's render> <out.png>
//   The catalogue holds the shipped symbols and, as other names (gen-message.swift
//   with NAME=…), the `clear` placement (core.message.clear) and the owner's
//   ring weight (core.message.owner, RING=5): one bundle, since two preview
//   bundles share one identifier and AppKit reads the first.
import AppKit

let args = CommandLine.arguments
let shipped = Bundle(path: "\(args[1])/c.bundle")!
let ownerFill = NSImage(contentsOfFile: args[2])!
let ownerOutline = NSImage(contentsOfFile: args[3])!
let outFile = args[4]

let pink = NSColor(srgbRed: 1, green: 0x4A / 255.0, blue: 0x8D / 255.0, alpha: 1)
/// TabGlyph.symbolConfiguration: 17 pt, scale large.
let bar = NSImage.SymbolConfiguration(pointSize: 17, weight: .regular, scale: .large)
/// The card's action row (PostActionPillView.glyphSymbolConfiguration): about 17 pt, medium.
let actionRow = NSImage.SymbolConfiguration(pointSize: 17, weight: .medium, scale: .medium)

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
func panel(_ r: NSRect, dark: Bool) {
    (dark ? NSColor(white: 0.07, alpha: 1) : NSColor(white: 0.95, alpha: 1)).setFill()
    NSBezierPath(roundedRect: r, xRadius: 18, yRadius: 18).fill()
}

let width: CGFloat = 1180, height: CGFloat = 2010
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width * 2), pixelsHigh: Int(height * 2), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: width, height: height)
NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSColor.white.setFill(); NSRect(x: 0, y: 0, width: width, height: height).fill()
var top = height - 40
text("core.message (#2643): the owner's speech bubble with the fold (revised 2026-12-02), the Messages glyph", NSPoint(x: 24, y: top), .black, 18, weight: .semibold)

// MARK: 1. The owner's preview beside the four symbols
top -= 30
text("1. The owner's renders (message-trait-pli-1024.png, message-trait-pli-contour-1024.png)  ·  the four symbols, 80 pt", NSPoint(x: 24, y: top), .darkGray, 12, weight: .medium)
let previewH: CGFloat = 300
top -= previewH + 10
ownerOutline.draw(in: NSRect(x: 24, y: top, width: previewH * 0.75, height: previewH * 0.75))
ownerFill.draw(in: NSRect(x: 24 + previewH * 0.75, y: top, width: previewH * 0.75, height: previewH * 0.75))
let four = ["core.message", "core.message.fill", "core.message.badge", "core.message.badge.fill"]
for (i, n) in four.enumerated() {
    let x = 520 + CGFloat(i % 2) * 300, y = top + (i < 2 ? 160 : 10)
    if let img = symbol(n, NSImage.SymbolConfiguration(pointSize: 80, weight: .regular), ink: .black) {
        img.draw(at: NSPoint(x: x, y: y + 20), from: .zero, operation: .sourceOver, fraction: 1)
    }
    text(n, NSPoint(x: x, y: y), .gray, 10)
}

// MARK: 2. The badge's placements
top -= 34
text("2. The badge: `set` (on the ring's centre line at the 45° point, its clearance cuts the ring, clear of the fold) and `clear` (pushed out until its gap only touches the edge). Shipped: set.",
     NSPoint(x: 24, y: top), .darkGray, 12, weight: .medium)
top -= 210
for (j, (label, base)) in [("set (shipped)", "core.message"), ("clear", "core.message.clear")].enumerated() {
    let x0 = 24 + CGFloat(j) * 580
    text(label, NSPoint(x: x0, y: top + 186), .black, 12, weight: .semibold)
    for (k, n) in ["\(base).badge", "\(base).badge.fill"].enumerated() {
        if let img = symbol(n, NSImage.SymbolConfiguration(pointSize: 64, weight: .regular), ink: .black) {
            img.draw(at: NSPoint(x: x0 + CGFloat(k) * 150, y: top + 60), from: .zero, operation: .sourceOver, fraction: 1)
        }
    }
    // At the bar's size, light and dark.
    for (d, dark) in [false, true].enumerated() {
        let sx = x0 + 320 + CGFloat(d) * 120
        panel(NSRect(x: sx, y: top + 40, width: 110, height: 120), dark: dark)
        for (k, n) in ["\(base).badge", "\(base).badge.fill"].enumerated() {
            if let img = symbol(n, bar, ink: dark ? .white : .black) {
                img.draw(at: NSPoint(x: sx + 55 - img.size.width / 2, y: top + 110 - CGFloat(k) * 52), from: .zero, operation: .sourceOver, fraction: 1)
            }
        }
    }
    text("64 pt", NSPoint(x: x0, y: top + 40), .gray, 10)
    text("17 pt (the bar's)", NSPoint(x: x0 + 320, y: top + 24), .gray, 10)
}

// MARK: 3. The ring's weight
top -= 40
text("3. The ring: the owner's 5 on 64 (8.5 units at this size) and the set's 6.4 units (shipped), at 17 pt beside Home and the gear, light and dark",
     NSPoint(x: 24, y: top), .darkGray, 12, weight: .medium)
top -= 150
for (j, (label, base)) in [("the owner's 5 (ring and fold)", "core.message.owner"), ("the set's 6.4 (shipped)", "core.message")].enumerated() {
    let x0 = 24 + CGFloat(j) * 580
    text(label, NSPoint(x: x0, y: top + 126), .black, 12, weight: .semibold)
    for (d, dark) in [false, true].enumerated() {
        let sx = x0 + CGFloat(d) * 280
        panel(NSRect(x: sx, y: top, width: 270, height: 116), dark: dark)
        let ink: NSColor = dark ? .white : .black
        let row = ["core.home", base, "core.settings", "core.home.fill", "\(base).fill", "core.settings.fill"]
        for (k, n) in row.enumerated() {
            guard let img = symbol(n, bar, ink: ink) else { continue }
            let cx = sx + 50 + CGFloat(k % 3) * 85, cy = top + (k < 3 ? 70 : 18)
            img.draw(at: NSPoint(x: cx - img.size.width / 2, y: cy), from: .zero, operation: .sourceOver, fraction: 1)
        }
    }
}

// MARK: 4. The bar row
top -= 40
text("4. The bar at 17 pt: [ Home · Messages · Profile ], light and dark, Messages selected and not, read and unread (one box per tab: the plain glyph in its badge variant's box, as TabGlyph draws it)",
     NSPoint(x: 24, y: top), .darkGray, 12, weight: .medium)

/// A tab's face as the shell draws it: the plain glyph in the badge
/// variant's box, bottom-left on the box's (TabGlyph.draw), or a system pair
/// in one box (TabFaces.system).
func face(_ glyph: String, selected: Bool, badged: Bool, ink: NSColor) -> (NSImage, NSSize)? {
    if glyph.hasPrefix("sys:") {
        guard let line = symbol(glyph, bar, ink: ink), let solid = symbol(glyph + ".fill", bar, ink: ink) else { return nil }
        return (selected ? solid : line, NSSize(width: max(line.size.width, solid.size.width), height: max(line.size.height, solid.size.height)))
    }
    let base = selected ? glyph + ".fill" : glyph
    let boxName = selected ? glyph + ".badge.fill" : glyph + ".badge"
    guard let img = symbol(badged ? boxName : base, bar, ink: ink), let box = symbol(boxName, bar, ink: ink) else { return nil }
    return (img, box.size)
}
let tabs: [(String, String)] = [("Home", "core.home"), ("Messages", "core.message"), ("Profile", "sys:person.crop.circle")]
for dark in [false, true] {
    for (messagesSelected, unread) in [(true, false), (true, true), (false, false), (false, true)] {
        top -= 104
        let ground = dark ? NSColor.black : NSColor.white
        ground.setFill(); NSRect(x: 0, y: top, width: width, height: 102).fill()
        let ink: NSColor = dark ? .white : .black
        text("\(dark ? "dark" : "light") · \(messagesSelected ? "Messages selected" : "Home selected") · \(unread ? "unread" : "read")",
             NSPoint(x: 24, y: top + 46), dark ? .lightGray : .darkGray, 11)
        // The bubble: one centred capsule, three items.
        let bubble = NSRect(x: width / 2 - 165, y: top + 12, width: 330, height: 80)
        (dark ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.97, alpha: 1)).setFill()
        NSBezierPath(roundedRect: bubble, xRadius: 40, yRadius: 40).fill()
        (dark ? NSColor(white: 0.3, alpha: 1) : NSColor(white: 0.85, alpha: 1)).setStroke()
        NSBezierPath(roundedRect: bubble, xRadius: 40, yRadius: 40).stroke()
        for (i, (label, glyph)) in tabs.enumerated() {
            let selected = messagesSelected ? i == 1 : i == 0
            let cx = bubble.minX + 55 + CGFloat(i) * 110
            if selected {
                (dark ? NSColor(white: 0.28, alpha: 1) : NSColor(white: 0.88, alpha: 1)).setFill()
                NSBezierPath(roundedRect: NSRect(x: cx - 50, y: bubble.minY + 6, width: 100, height: 68), xRadius: 34, yRadius: 34).fill()
            }
            guard let (img, box) = face(glyph, selected: selected, badged: unread && i == 1, ink: ink) else { continue }
            img.draw(at: NSPoint(x: cx - box.width / 2, y: bubble.minY + 32), from: .zero, operation: .sourceOver, fraction: 1)
            text(label, NSPoint(x: cx, y: bubble.minY + 12), ink, 10, weight: .medium, centred: true)
        }
        // The Messages tab beside the bar, ×2.5, for a closer look.
        if let (img, _) = face("core.message", selected: messagesSelected, badged: unread, ink: ink) {
            let zoom: CGFloat = 2.5
            img.draw(in: NSRect(x: width - 160, y: top + 18, width: img.size.width * zoom, height: img.size.height * zoom))
            text("Messages ×2.5", NSPoint(x: width - 160, y: top + 4), dark ? .lightGray : .darkGray, 9)
        }
    }
}

// MARK: 5. Beside the comment glyph
top -= 40
text("5. Messages (core.message) beside the post's comment glyph (core.comment, unchanged): in the bar (17 pt .large) and at the action row's size (17 pt medium)",
     NSPoint(x: 24, y: top), .darkGray, 12, weight: .medium)
top -= 150
for (d, dark) in [false, true].enumerated() {
    let sx = 24 + CGFloat(d) * 566
    panel(NSRect(x: sx, y: top, width: 556, height: 136), dark: dark)
    let ink: NSColor = dark ? .white : .black
    let items: [(String, NSImage.SymbolConfiguration, String)] = [
        ("core.message", bar, "Messages, bar"), ("core.comment", bar, "comment, bar"),
        ("core.message", actionRow, "Messages, row"), ("core.comment", actionRow, "comment, row"),
        ("core.message.fill", bar, "Messages filled"), ("core.comment.fill", bar, "comment filled"),
    ]
    for (k, (n, cfg, label)) in items.enumerated() {
        guard let img = symbol(n, cfg, ink: ink) else { continue }
        let cx = sx + 50 + CGFloat(k) * 90
        img.draw(at: NSPoint(x: cx - img.size.width / 2, y: top + 70), from: .zero, operation: .sourceOver, fraction: 1)
        // ×3 below, the same image enlarged.
        let zoom: CGFloat = 1.6
        img.draw(in: NSRect(x: cx - img.size.width * zoom / 2, y: top + 24, width: img.size.width * zoom, height: img.size.height * zoom))
        text(label, NSPoint(x: cx, y: top + 8), dark ? .lightGray : .darkGray, 9, centred: true)
    }
}
text("Rendered from the compiled catalogue (actool) by dev/symbols/tabs/message/source/render-board.swift. The bubble approximates the bar; the simulator captures show the real one. Profile shows the placeholder a member without an avatar sees.",
     NSPoint(x: 24, y: 10), .darkGray, 9)
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outFile))
print("wrote \(outFile)")
