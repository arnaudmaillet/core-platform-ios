// The friends board (#2603): the owner's drawing, core.friends.fill traced
// from it and core.friends derived, large; then both after a name at 13, 15
// and 17 pt semibold — the glyph at the name's font, small scale, 4 pt after
// it, on its baseline, in the accent as text (00838C light, 00E5F5 dark) —
// light and dark, as `FriendsNameLabel` draws them.
// usage: swift board-friends.swift <dir holding c.bundle> <drawing.png> <out.png>
import AppKit

let args = CommandLine.arguments
let bundle = Bundle(path: "\(args[1])/c.bundle")!
let drawing = NSImage(contentsOfFile: args[2])!
let outFile = args[3]

let accentLight = NSColor(srgbRed: 0, green: 0x83 / 255.0, blue: 0x8C / 255.0, alpha: 1)
let accentDark = NSColor(srgbRed: 0, green: 0xE5 / 255.0, blue: 0xF5 / 255.0, alpha: 1)

func glyph(_ name: String, font: NSFont, scale: NSImage.SymbolScale, colour: NSColor) -> NSImage {
    let configuration = NSImage.SymbolConfiguration(pointSize: font.pointSize, weight: .semibold, scale: scale)
        .applying(NSImage.SymbolConfiguration(paletteColors: [colour]))
    return NSImage(symbolName: name, bundle: bundle, variableValue: 1)!.withSymbolConfiguration(configuration)!
}

func text(_ s: String, at p: NSPoint, font: NSFont, colour: NSColor) {
    (s as NSString).draw(at: p, withAttributes: [.font: font, .foregroundColor: colour])
}

let width: CGFloat = 1100, panelH: CGFloat = 330
let height = 40 + 2 * panelH
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width * 2), pixelsHigh: Int(height * 2), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: width, height: height)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSColor.white.setFill()
NSRect(x: 0, y: 0, width: width, height: height).fill()
text("core.friends.fill (traced) · core.friends (derived) — #2603", at: NSPoint(x: 20, y: height - 30),
     font: .systemFont(ofSize: 15, weight: .semibold), colour: .black)

for (index, dark) in [false, true].enumerated() {
    let top = height - 40 - CGFloat(index) * panelH
    let ground = dark ? NSColor.black : NSColor.white
    let ink = dark ? NSColor.white : NSColor.black
    let accent = dark ? accentDark : accentLight
    ground.setFill()
    NSRect(x: 0, y: top - panelH, width: width, height: panelH).fill()
    text(dark ? "Dark" : "Light", at: NSPoint(x: 20, y: top - 24), font: .systemFont(ofSize: 12, weight: .semibold), colour: .gray)

    // The drawing (64 px, shown at 128 pt), then both symbols large.
    let row = top - 170
    if dark {
        let inverted = NSImage(size: drawing.size)
        inverted.lockFocus()
        drawing.draw(in: NSRect(origin: .zero, size: drawing.size))
        NSColor.white.set()
        NSRect(origin: .zero, size: drawing.size).fill(using: .sourceAtop)
        inverted.unlockFocus()
        inverted.draw(in: NSRect(x: 20, y: row, width: 128, height: 128))
    } else {
        drawing.draw(in: NSRect(x: 20, y: row, width: 128, height: 128))
    }
    text("drawing", at: NSPoint(x: 20, y: row - 18), font: .systemFont(ofSize: 11), colour: .gray)
    var x: CGFloat = 180
    for name in ["core.friends.fill", "core.friends"] {
        let big = glyph(name, font: .systemFont(ofSize: 96), scale: .medium, colour: ink)
        big.draw(in: NSRect(x: x, y: row + (128 - big.size.height) / 2, width: big.size.width, height: big.size.height))
        text(name, at: NSPoint(x: x, y: row - 18), font: .systemFont(ofSize: 11), colour: .gray)
        x += big.size.width + 40
    }

    // After a name, at 13, 15 and 17 pt, both glyphs.
    var lineY = row - 60
    for name in ["core.friends.fill", "core.friends"] {
        var column: CGFloat = 20
        for size in [CGFloat(13), 15, 17] {
            let font = NSFont.systemFont(ofSize: size, weight: .semibold)
            let words = "Alexandra Martin"
            text(words, at: NSPoint(x: column, y: lineY), font: font, colour: ink)
            let wordsWidth = (words as NSString).size(withAttributes: [.font: font]).width
            let image = glyph(name, font: font, scale: .small, colour: accent)
            // AppKit draws text from its descender: the baseline is at -descender.
            let baseline = lineY - font.descender
            let below = image.alignmentRect.minY
            image.draw(in: NSRect(x: column + wordsWidth + 4, y: baseline - below, width: image.size.width, height: image.size.height))
            text("\(Int(size)) pt", at: NSPoint(x: column, y: lineY - 16), font: .systemFont(ofSize: 10), colour: .gray)
            column += wordsWidth + image.size.width + 70
        }
        text(name == "core.friends" ? "(derived outline: the map's Friends filter at rest)" : "(after a friend's name)",
             at: NSPoint(x: column, y: lineY), font: .systemFont(ofSize: 11), colour: .gray)
        lineY -= 46
    }
}
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outFile))
print("wrote \(outFile)")
