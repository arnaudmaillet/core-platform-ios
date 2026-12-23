import CoreGraphics
import CoreText
import UIKit

/// The picture of a place's name (#3103): quiet grey text in the ink of the
/// base map's own labels (`MapboxCalmBase.ink`), so the two read as one map —
/// or, for the place in the reticle, its name and its count in one light
/// bubble. Drawn once per words and look, then shown by the faces' layer
/// (`MapPlaceLabels`).
struct MapPlaceLabelArt: Hashable {
    let name: String
    /// "1.2K" in the bubble; nil: a name alone, bare.
    var count: String?
    let isDark: Bool
    /// The text's size, in points (`fontSize(for:)`).
    let fontSize: CGFloat
    /// Pixels a point.
    let scale: CGFloat

    /// The names' size at the default text size: the base map's labels'.
    static let baseSize: CGFloat = 13
    /// The largest they grow with Dynamic Type: past it a few names would
    /// fill the map. VoiceOver and the place's page have no such ceiling.
    static let largestSize: CGFloat = 20
    /// The bubble's room round its words.
    static let padding = CGSize(width: 12, height: 6)
    /// The widest a bubble's name gets, in text sizes: "Saint-Quentin…".
    static let widestName: CGFloat = 13
    /// The room the picture keeps round the label: its halo, its shadow.
    static let margin: CGFloat = 8

    /// The text's size for the viewer's Dynamic Type.
    static func fontSize(for traits: UITraitCollection) -> CGFloat {
        min(UIFontMetrics(forTextStyle: .footnote).scaledValue(for: baseSize, compatibleWith: traits), largestSize)
    }

    var key: String {
        "place:\(name)|\(count ?? "")|\(isDark ? 1 : 0)|\(Int(fontSize * 10))|\(Int(scale))"
    }

    /// The label's size, in points, its margin aside.
    var size: CGSize {
        let words = nameWidth + countWidth
        let height = ceil(nameFont.lineHeight)
        guard count != nil else { return CGSize(width: words, height: height) }
        return CGSize(width: words + 2 * Self.padding.width, height: height + 2 * Self.padding.height)
    }

    // MARK: - Words

    private var nameFont: UIFont { .systemFont(ofSize: fontSize, weight: count == nil ? .medium : .semibold) }
    private var countFont: UIFont { .systemFont(ofSize: fontSize, weight: .regular) }
    private var countWords: String? { count.map { " · " + $0 } }

    private var nameWidth: CGFloat {
        ceil(min(Self.width(of: name, font: nameFont), Self.widestName * fontSize))
    }

    private var countWidth: CGFloat {
        countWords.map { ceil(Self.width(of: $0, font: countFont)) } ?? 0
    }

    private static func width(of text: String, font: UIFont) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: font]).width
    }

    // MARK: - Drawing

    /// The label with its margin round it.
    func draw() -> CGImage? {
        let size = size
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        let canvas = CGSize(width: size.width + 2 * Self.margin, height: size.height + 2 * Self.margin)
        let body = CGRect(origin: CGPoint(x: Self.margin, y: Self.margin), size: size)
        return UIGraphicsImageRenderer(size: canvas, format: format).image { renderer in
            if count == nil {
                drawName(in: body, context: renderer.cgContext)
            } else {
                drawBubble(in: body, context: renderer.cgContext)
            }
        }.cgImage
    }

    /// The bare name over its halo, as the base map writes its own.
    private func drawName(in body: CGRect, context: CGContext) {
        let ink = MapboxCalmBase.ink(dark: isDark)
        let halo: [NSAttributedString.Key: Any] = [
            .font: nameFont, .foregroundColor: ink.halo, .strokeColor: ink.halo,
            // A share of the text's size, in percent: 1.5 pt each side.
            .strokeWidth: -300 / fontSize
        ]
        context.setLineJoin(.round)
        line(name, halo).draw(in: body)
        line(name, [.font: nameFont, .foregroundColor: ink.text]).draw(in: body)
    }

    private func drawBubble(in body: CGRect, context: CGContext) {
        let shape = UIBezierPath(roundedRect: body, cornerRadius: body.height / 2)
        context.saveGState()
        context.setShadow(
            offset: CGSize(width: 0, height: 1), blur: 4,
            color: UIColor.black.withAlphaComponent(isDark ? 0.5 : 0.18).cgColor
        )
        (isDark ? UIColor(white: 0.17, alpha: 1) : .white).setFill()
        shape.fill()
        context.restoreGState()
        UIColor(white: isDark ? 1 : 0, alpha: isDark ? 0.14 : 0.08).setStroke()
        let rim = UIBezierPath(
            roundedRect: body.insetBy(dx: 0.25, dy: 0.25), cornerRadius: body.height / 2 - 0.25
        )
        rim.lineWidth = 0.5
        rim.stroke()
        let words = body.insetBy(dx: Self.padding.width, dy: Self.padding.height)
        let nameRect = CGRect(x: words.minX, y: words.minY, width: nameWidth, height: words.height)
        line(name, [.font: nameFont, .foregroundColor: UIColor(white: isDark ? 1 : 0.07, alpha: 1)]).draw(in: nameRect)
        guard let countWords else { return }
        let countRect = CGRect(x: nameRect.maxX, y: words.minY, width: countWidth, height: words.height)
        // 4.5:1 or more on the bubble, light and dark.
        line(countWords, [.font: countFont, .foregroundColor: UIColor(white: isDark ? 0.72 : 0.38, alpha: 1)])
            .draw(in: countRect)
    }

    /// One line, cut with "…" where it does not fit.
    private func line(_ text: String, _ attributes: [NSAttributedString.Key: Any]) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        paragraph.alignment = .left
        var attributes = attributes
        attributes[.paragraphStyle] = paragraph
        return NSAttributedString(string: text, attributes: attributes)
    }
}
