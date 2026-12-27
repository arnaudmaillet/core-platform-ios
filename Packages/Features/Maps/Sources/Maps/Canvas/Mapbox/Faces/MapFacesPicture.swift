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
        /// A heard face's last frame, frozen as it stopped being heard
        /// (#2950), drawn at the shape the face had then — or a cover
        /// reduced while its face is not drawn (#3166).
        case still(CGImage, aspect: MapFaceAspect)
    }

    let content: Content

    #if DEBUG || LOAD_SUITE
    /// The decoded images it is drawn from (#3166). A still is encoded
    /// (`MapMarkerStill`): it holds none.
    var sources: [CGImage] {
        switch content {
        case .cover(let cover, let preview): [cover, preview].compactMap { $0 }
        case .icon(let image), .avatar(let image): [image]
        case .still, .name, .swatch: []
        }
    }
    #endif

    /// The face's kind for the rim's rule (`MapFaceRim`); nil for a
    /// synthetic swatch, which keeps the rim.
    var rimKind: MapFaceRim.Kind? {
        switch content {
        case .cover, .still: .cover
        case .icon: .icon
        case .avatar: .avatar
        case .name: .name
        case .swatch: nil
        }
    }

    /// Whether the face goes bare (#2756, #2792, `MapFaceRim`): an icon
    /// floats on the blurred map, no rim round it and the map in its mark's
    /// cut; a cover, an avatar or a name keeps the rim.
    var isBare: Bool { rimKind.map { !MapFaceRim.wearsRim($0) } ?? false }

    /// The shape a top face showing it takes (#2785): a cover's media's —
    /// read from the decoded cover, which keeps its media's aspect (the
    /// backend caps the thumbnail's long side, the clip's poster is its first
    /// frame) — and square for anything else.
    var aspect: MapFaceAspect {
        if case .still(_, let aspect) = content { return aspect }
        guard case .cover = content else { return .square }
        return MapFaceAspect.of(shownCover)
    }

    /// The cover a cover face shows: the preview's first frame where the
    /// thumbnail is black (#2609's note).
    private var shownCover: CGImage? {
        guard case .cover(let cover, let preview) = content else { return nil }
        if let preview, Self.luminance(of: cover) < Self.blackLuminance { return preview }
        return cover
    }

    /// The ground a name is written on, and its ink.
    static let nameGround = CGColor(srgbRed: 0.11, green: 0.11, blue: 0.13, alpha: 1)
    /// Below this mean luminance a cover reads as black.
    static let blackLuminance = 0.06

    /// The picture `card` shows for a post of `kind`, named `name` when it
    /// has nothing else. Main thread: it reads the card's views.
    @MainActor
    static func read(card: PinCardView, isText: Bool, name: String) -> MapFacePicture {
        // Reduced before its face was ever drawn (#3166).
        if !isText, let still = card.keptStill {
            return MapFacePicture(content: .still(still, aspect: MapFaceAspect.of(still)))
        }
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

    /// A text post's picture in its bubble (#2925): its icon, or
    /// the words' glyph — never its author's avatar, which only the mark of
    /// someone the viewer knows shows. Main thread: it reads the card.
    @MainActor
    static func bubble(card: PinCardView) -> MapFacePicture {
        if let icon = card.wornIcon?.art.firstFrame()?.cgImage { return MapFacePicture(content: .icon(icon)) }
        return wordsGlyph.map { MapFacePicture(content: .icon($0)) } ?? MapFacePicture(content: .name(""))
    }

    /// The glyph a text post with no icon wears in its bubble: the app's
    /// message bubble (`core.message`), in the secondary ink.
    @MainActor
    static let wordsGlyph: CGImage? = {
        let configuration = UIImage.SymbolConfiguration(pointSize: CGFloat(MapFacesAtlas.cell) * 0.5, weight: .medium)
        guard let symbol = AppSymbol.message.image(configuration)?
            .withTintColor(UIColor(white: 0.42, alpha: 1), renderingMode: .alwaysOriginal) else { return nil }
        return UIGraphicsImageRenderer(size: symbol.size).image { _ in symbol.draw(at: .zero) }.cgImage
    }()

    /// The cell's picture, square, at the atlas's cell size. Any thread. A
    /// cover of a portrait or landscape media (#2785) is cropped to its
    /// face's shape and drawn stretched into the square cell: the shader
    /// fills the face's rectangle from it (`MapFaceInstance.content`), and a
    /// square face shows its centre square, as before.
    func draw(side: Int = MapFacesAtlas.cell) -> CGImage? {
        switch content {
        case .cover:
            guard let cover = shownCover else { return nil }
            let aspect = MapFaceAspect.of(cover)
            guard aspect != .square else { return cover }
            return Self.stretched(cover, cropTo: aspect.ratio, side: side)
        case .still(let image, let aspect):
            guard aspect != .square else { return image }
            return Self.stretched(image, cropTo: aspect.ratio, side: side)
        case .avatar(let avatar):
            return avatar
        case .icon(let icon):
            return Self.square(side: side) { context, rect in
                // No ground: the shader lays the icon on the blurred map
                // (`MapFacesBackdrop`, #2756).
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

    /// `image`'s centre cropped to `ratio` (width over height), drawn into
    /// a `side` square (#2785).
    static func stretched(_ image: CGImage, cropTo ratio: Double, side: Int) -> CGImage? {
        let crop = centre(of: CGSize(width: image.width, height: image.height), ratio: ratio).integral
        guard let cropped = image.cropping(to: crop) else { return nil }
        return square(side: side) { context, rect in context.draw(cropped, in: rect) }
    }

    /// The largest rect of `ratio` (width over height) centred in `size`.
    static func centre(of size: CGSize, ratio: Double) -> CGRect {
        guard size.width > 0, size.height > 0, ratio > 0 else { return CGRect(origin: .zero, size: size) }
        let width = min(size.width, size.height * CGFloat(ratio))
        let height = width / CGFloat(ratio)
        return CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height)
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

/// What the post is, in its face's round badge (#2628, #2756, #3046 —
/// `MapFaceBadgeArt`): the marker's own badge (a lock), else a clip, a voice.
/// Each is one shared atlas cell: the glyph, white, on the mark's ground — or
/// over its author's darkened avatar.
enum MapFaceBadge: Equatable, Hashable {
    case lock
    case video
    case voice

    var key: String {
        switch self {
        case .lock: "badge:lock"
        case .video: "badge:video"
        case .voice: "badge:voice"
        }
    }

    /// The badge for a marker dressed in `dress`, showing `pin`. The voice's
    /// is the question every marker asks (#3045,
    /// `MapPin.wearsVoiceMark(showsVoice:)`): with voice posts not drawn
    /// (`VoicePostDisplay.areDrawn`, the scene's `showsVoice`), a text pin
    /// whose caption speaks wears none — its post opens with no voice.
    static func of(dress: MapMarkerDress, pin: MapPin, showsVoice: Bool) -> MapFaceBadge? {
        switch dress.badge {
        case .lock: return .lock
        case nil: break
        }
        if pin.kind == .video { return .video }
        if pin.wearsVoiceMark(showsVoice: showsVoice) { return .voice }
        return nil
    }

    /// The mark's ground (`AvatarMarkCut.markColor`, #48484A) in sRGB
    /// components: the atlas cell's fill, and the shader's beyond the cell.
    static let ground: (red: Double, green: Double, blue: Double) = {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        AvatarMarkCut.markColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return (Double(red), Double(green), Double(blue))
    }()

    /// The glyph's share of the cell, which the shader maps onto the
    /// badge's diameter: the row's 9 pt glyph in its 14 pt oval.
    static let glyphInset = (1 - AvatarMarkCut.glyphShare) / 2

    /// The glyph alone, white, at a `side` cell's size. Main thread:
    /// symbols are UIKit's.
    @MainActor
    func glyph(side: Int = MapFacesAtlas.cell) -> CGImage? {
        let configuration = UIImage.SymbolConfiguration(
            pointSize: CGFloat(side) * AvatarMarkCut.glyphShare, weight: .bold
        )
        // The owner's play glyph, as every play is (#2276); SF's for the rest.
        let symbol = (self == .video
            ? AppSymbol.play.image(configuration)
            : UIImage.symbol(named: symbolName, configuration: configuration)
        )?.withTintColor(.white, renderingMode: .alwaysOriginal)
        return symbol.flatMap { image in
            UIGraphicsImageRenderer(size: image.size).image { _ in image.draw(at: .zero) }.cgImage
        }
    }

    /// The badge's picture, square: the glyph on the mark's ground. Main
    /// thread: symbols are UIKit's.
    @MainActor
    func picture(side: Int = MapFacesAtlas.cell) -> CGImage? {
        let glyph = glyph(side: side)
        return MapFacePicture.square(side: side) { context, rect in
            context.setFillColor(CGColor(srgbRed: Self.ground.red, green: Self.ground.green,
                                         blue: Self.ground.blue, alpha: 1))
            context.fill(rect)
            if let glyph {
                let inset = rect.width * Self.glyphInset
                context.draw(glyph, in: MapFacePicture.aspectFit(glyph, in: rect.insetBy(dx: inset, dy: inset)))
            }
        }
    }

    private var symbolName: String {
        switch self {
        case .lock: AppSymbol.lock.name(role: .overMedia)
        case .video: AppSymbol.videoCamera.name(role: .overMedia)
        case .voice: AppSymbol.waveform.name(role: .overMedia)
        }
    }
}
