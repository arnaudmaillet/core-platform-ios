import CoreGraphics
import CoreText
import DesignSystem
import UIKit

/// What a face shows in its circle (#2628, the owner's look), read from the
/// marker's card on the main thread and drawn into an atlas cell off it.
///
/// - **A media post**: its cover — or, where the thumbnail is black, the
///   preview sheet's first frame (#2609's note: some clips' covers are).
/// - **A text post**: its icon on a disc; else its author's avatar.
/// - **Nothing to show**: a dark disc with a name in it (Core Text).
struct MapFacePicture: @unchecked Sendable {
    enum Content {
        case cover(CGImage, preview: CGImage?)
        case icon(CGImage)
        case avatar(CGImage)
        case name(String)
        /// A synthetic face's picture (`-map-faces-synthetic`): a hue and a
        /// number.
        case swatch(hue: Double, label: String)
    }

    let content: Content

    /// The ground a name is written on, and its ink.
    static let nameGround = CGColor(srgbRed: 0.11, green: 0.11, blue: 0.13, alpha: 1)
    /// The disc an icon sits on.
    static let iconGround = CGColor(srgbRed: 0.96, green: 0.96, blue: 0.97, alpha: 1)
    /// Below this mean luminance a cover reads as black.
    static let blackLuminance = 0.06

    /// The picture `card` shows for a post of `kind`, named `name` when it
    /// has nothing else. Main thread: it reads the card's views.
    @MainActor
    static func read(card: PinCardView, isText: Bool, name: String) -> MapFacePicture {
        let preview = card.wornPreview?.art.firstFrame()?.cgImage
        if !isText, let cover = card.imageView.image?.cgImage ?? preview {
            return MapFacePicture(content: .cover(cover, preview: preview))
        }
        if let icon = card.wornIcon?.art.firstFrame()?.cgImage {
            return MapFacePicture(content: .icon(icon))
        }
        if let avatar = card.textAvatar?.cgImage {
            return MapFacePicture(content: .avatar(avatar))
        }
        return MapFacePicture(content: .name(name))
    }

    /// The cell's picture, square, at the atlas's cell size. Any thread.
    func draw(side: Int = MapFacesAtlas.cell) -> CGImage? {
        switch content {
        case .cover(let cover, let preview):
            if let preview, Self.luminance(of: cover) < Self.blackLuminance { return preview }
            return cover
        case .avatar(let avatar):
            return avatar
        case .icon(let icon):
            return Self.square(side: side) { context, rect in
                context.setFillColor(Self.iconGround)
                context.fill(rect)
                let inset = rect.insetBy(dx: rect.width * 0.17, dy: rect.height * 0.17)
                context.draw(icon, in: Self.aspectFit(icon, in: inset))
            }
        case .name(let name):
            return Self.square(side: side) { context, rect in
                context.setFillColor(Self.nameGround)
                context.fill(rect)
                Self.write(name, in: rect, context: context)
            }
        case .swatch(let hue, let label):
            // A synthetic face (`-map-faces-synthetic`): Debug only.
            #if DEBUG
            return MapFacesQA.swatch(hue: hue, label: label, side: side)
            #else
            _ = (hue, label)
            return nil
            #endif
        }
    }

    // MARK: - Drawing

    /// The mean luminance of `image`, from a 4 × 4 reduction.
    static func luminance(of image: CGImage) -> Double {
        let side = 4
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return 1 }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        var total = 0.0
        for index in stride(from: 0, to: pixels.count, by: 4) {
            total += 0.2126 * Double(pixels[index]) + 0.7152 * Double(pixels[index + 1])
                + 0.0722 * Double(pixels[index + 2])
        }
        return total / Double(side * side) / 255
    }

    static func square(side: Int, _ body: (CGContext, CGRect) -> Void) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        context.interpolationQuality = .high
        body(context, CGRect(x: 0, y: 0, width: side, height: side))
        return context.makeImage()
    }

    static func aspectFit(_ image: CGImage, in rect: CGRect) -> CGRect {
        let width = CGFloat(max(image.width, 1))
        let height = CGFloat(max(image.height, 1))
        let fit = min(rect.width / width, rect.height / height)
        return CGRect(
            x: rect.midX - width * fit / 2, y: rect.midY - height * fit / 2, width: width * fit, height: height * fit
        )
    }

    /// `name` in white, bold, on one line inside the disc's inner 70 %,
    /// shrunk to fit (Core Text: no UIKit off the main thread).
    static func write(_ name: String, in rect: CGRect, context: CGContext) {
        let words = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return }
        let room = rect.width * 0.7
        var size = rect.height * 0.26
        var line: CTLine?
        var bounds = CGRect.zero
        while size >= rect.height * 0.1 {
            let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, size, nil)
                ?? CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil)
            let attributes: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1),
            ]
            let made = CTLineCreateWithAttributedString(NSAttributedString(string: words, attributes: attributes))
            bounds = CTLineGetBoundsWithOptions(made, .useOpticalBounds)
            line = made
            if bounds.width <= room { break }
            size *= 0.88
        }
        guard var drawn = line else { return }
        if bounds.width > room,
           let ellipsis = CTLineCreateTruncatedLine(drawn, Double(room), .end, nil) {
            drawn = ellipsis
            bounds = CTLineGetBoundsWithOptions(drawn, .useOpticalBounds)
        }
        context.textPosition = CGPoint(
            x: rect.midX - bounds.width / 2 - bounds.minX, y: rect.midY - bounds.height / 2 - bounds.minY
        )
        CTLineDraw(drawn, context)
    }
}

/// The small sticker at a face's lower left (#2628): the marker's own badge
/// (its country's flag, a city, a lock), else what the post is — a clip, a
/// voice. Each is one shared atlas cell.
enum MapFaceBadge: Equatable, Hashable {
    case flag(String)
    case city
    case lock
    case video
    case voice

    var key: String {
        switch self {
        case .flag(let code): "badge:flag:\(code)"
        case .city: "badge:city"
        case .lock: "badge:lock"
        case .video: "badge:video"
        case .voice: "badge:voice"
        }
    }

    /// The badge for a marker dressed in `dress`, showing a post of `kind`.
    static func of(dress: MapMarkerDress, kind: MapPin.Kind, hasVoice: Bool) -> MapFaceBadge? {
        switch dress.badge {
        case .flag(let code): return .flag(code)
        case .city: return .city
        case .lock: return .lock
        case nil: break
        }
        if kind == .video { return .video }
        if hasVoice { return .voice }
        return nil
    }

    /// The glyph ground (the card's badge's, `MapMarkerDecorations`).
    static let glyphGround = CGColor(srgbRed: 0.16, green: 0.16, blue: 0.16, alpha: 1)

    /// The badge's picture, square. Main thread: symbols and flags are
    /// UIKit's.
    @MainActor
    func picture(side: Int = MapFacesAtlas.cell) -> CGImage? {
        if case .flag(let code) = self, let flag = FlagPalette.entry(for: code).image?.cgImage {
            return MapFacePicture.square(side: side) { context, rect in
                context.setFillColor(CGColor(gray: 1, alpha: 1))
                context.fill(rect)
                // A round flag fills the disc, a little past its edge.
                let bleed = rect.insetBy(dx: -rect.width / 8, dy: -rect.height / 8)
                context.draw(flag, in: MapFacePicture.aspectFit(flag, in: bleed))
            }
        }
        let configuration = UIImage.SymbolConfiguration(pointSize: CGFloat(side) * 0.3, weight: .bold)
        // The owner's play glyph, as every play is (#2276); SF's for the rest.
        let symbol = (self == .video
            ? AppSymbol.play.image(configuration)
            : UIImage(systemName: symbolName, withConfiguration: configuration)
        )?.withTintColor(.white, renderingMode: .alwaysOriginal)
        let glyph = symbol.flatMap { image in
            UIGraphicsImageRenderer(size: image.size).image { _ in image.draw(at: .zero) }.cgImage
        }
        return MapFacePicture.square(side: side) { context, rect in
            context.setFillColor(Self.glyphGround)
            context.fill(rect)
            if let glyph {
                context.draw(glyph, in: MapFacePicture.aspectFit(glyph, in: rect.insetBy(dx: rect.width * 0.26,
                                                                                         dy: rect.height * 0.26)))
            }
        }
    }

    private var symbolName: String {
        switch self {
        case .flag: "flag.fill"
        case .city: "building.2.fill"
        case .lock: "lock.fill"
        case .video: "video.fill"
        case .voice: "waveform"
        }
    }
}
