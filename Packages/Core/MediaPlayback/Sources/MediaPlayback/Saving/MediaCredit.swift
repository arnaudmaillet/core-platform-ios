import CoreGraphics
import UIKit

/// The small mark a saved post keeps its author by (#3111): "@handle",
/// at the bottom right of the picture, white over a soft shadow.
///
/// ⚠️ **DRAWN AS AN OVERLAY, BY THE EXPORT'S OWN RASTERISER.** A photograph and
/// a film take the same mark through the same drawing
/// (`OverlayRasterizer.composite`), so the two cannot come to look different.
public struct MediaCredit: Equatable, Sendable {
    /// What the mark says: the author's handle and nothing else.
    ///
    /// ⚠️ NOT THE APP'S NAME. The one it has now is a working name (the owner,
    /// 2026-12-24), and a saved picture keeps its mark for good.
    public let text: String

    /// - Parameter handle: the author's, without its "@".
    public init(handle: String) {
        text = "@\(handle)"
    }

    /// Every measure is a share of the picture's SHORTER side, so the mark is
    /// as big on a portrait film as on a landscape one.
    enum Metrics {
        static let textSize: CGFloat = 0.036
        static let margin: CGFloat = 0.04
        static let shadowBlur: CGFloat = 0.012
        /// The longest the mark runs, as a share of the picture's width: a very
        /// long handle is set smaller rather than cut.
        static let longest: CGFloat = 0.8
    }

    /// The mark laid on one picture: where it goes, and what draws it.
    struct Mark: Sendable {
        let overlay: FrameOverlay
        let artwork: Artwork
        /// The words' box in the picture, y down. Tests.
        let words: CGRect
    }

    /// The mark's one drawing, whatever it is asked for.
    struct Artwork: OverlayArtwork {
        let image: CGImage

        func sticker(_ id: String, atSeconds seconds: Double, side: Int) -> CGImage? { image }
    }

    /// The mark for a picture `frame` pixels big, upright. Nil for a picture
    /// too small to carry one.
    func mark(on frame: CGSize) -> Mark? {
        let short = min(frame.width, frame.height)
        guard short.isFinite, short >= 64 else { return nil }
        var words = Self.typeset(text, size: short * Metrics.textSize)
        let widest = frame.width * Metrics.longest
        if words.size().width > widest {
            words = Self.typeset(text, size: short * Metrics.textSize * widest / words.size().width)
        }
        let box = words.size()
        let halo = (short * Metrics.shadowBlur * 2).rounded(.up)
        let bitmap = CGSize(width: (box.width + 2 * halo).rounded(.up), height: (box.height + 2 * halo).rounded(.up))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        format.preferredRange = .standard
        let drawn = UIGraphicsImageRenderer(size: bitmap, format: format).image { _ in
            words.draw(at: CGPoint(x: halo, y: halo))
        }
        guard let image = drawn.cgImage else { return nil }
        let margin = short * Metrics.margin
        let place = CGRect(
            x: frame.width - margin - box.width, y: frame.height - margin - box.height,
            width: box.width, height: box.height
        )
        let centre = CGPoint(x: place.midX / frame.width, y: place.midY / frame.height)
        // The rasteriser sizes a sticker by its longer side, as a share of the
        // picture's width: the scale that gives the drawing back its own pixels.
        let side = Double(max(image.width, image.height))
        let scale = side / (OverlayRasterizer.artSize * Double(frame.width))
        return Mark(
            overlay: FrameOverlay(
                id: "credit", content: .sticker(id: "credit"),
                placement: OverlayPlacement(centre: centre, scale: scale)
            ),
            artwork: Artwork(image: image), words: place
        )
    }

    private static func typeset(_ text: String, size: CGFloat) -> NSAttributedString {
        let shadow = NSShadow()
        shadow.shadowColor = UIColor.black.withAlphaComponent(0.55)
        shadow.shadowBlurRadius = size * Metrics.shadowBlur / Metrics.textSize
        shadow.shadowOffset = CGSize(width: 0, height: size * 0.04)
        return NSAttributedString(string: text, attributes: [
            .font: UIFont.systemFont(ofSize: size, weight: .semibold),
            .foregroundColor: UIColor.white.withAlphaComponent(0.92),
            .shadow: shadow
        ])
    }
}
