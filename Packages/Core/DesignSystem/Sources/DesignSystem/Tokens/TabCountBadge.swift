import UIKit

/// A tab's glyph with a count cut into it (#3258): the number on a pill in the
/// badge's pink, and a clear ring round the pill taken out of the glyph.
///
/// ⚠️ A TRUE CUTOUT, as the avatar's dot is (`TabAvatarBadge`): the bar's glass
/// shows through the ring, never a stroke in a guessed colour.
///
/// ⚠️ THE PILL'S LEADING EDGE IS FIXED and the pill grows outwards: the cut into
/// the glyph is the same for 3, 12 and "99+", and the glyph never moves.
///
/// ⚠️ THE ROOM FOR THE PILL IS KEPT OUT OF WHAT THE BAR PLACES (the image's
/// alignment rectangle stays the plain face's box), and it is on the PILL'S
/// SIDE ONLY. The bar centres the alignment rectangle, but it gives an item the
/// width of its whole image or of its title, whichever is wider: with the same
/// room on both sides, "99+" made every item 13 pt wider, and the bar 40 pt
/// (measured, iOS 27.2). On one side, the image stays narrower than "Messages".
@MainActor
public enum TabCountBadge {
    /// The pill's height, and the width of a pill of one digit: a circle.
    public static let height: CGFloat = 15
    /// The digits. ⚠️ NOT THE APP'S TEXT SCALE: a tab's glyph keeps its size at
    /// every text size (#1692), and so does what is cut into it.
    static let font = UIFont.systemFont(ofSize: 10.5, weight: .bold)
    /// The clear ring round the pill: the shared mark cut's gap.
    public static let gap: CGFloat = AvatarMarkCut.gap
    /// Between the digits and the pill's ends, past one digit.
    private static let sidePadding: CGFloat = 4

    /// The pill's leading edge and its middle's height, from the middle of the
    /// dot the glyph's art holds: a little higher than the dot, so the cut
    /// leaves the speech bubble's smile whole.
    private static let fromTheDot = CGPoint(x: -6.3, y: -2.4)

    /// The Messages glyph's dot in the glyph's box: the only tab that counts.
    private static let dot: CGRect = TabAvatarBadge.dotBounds(of: .messages) ?? CGRect(x: 19, y: 2, width: 7, height: 7)

    /// The pill for `text`, in the glyph's box.
    static func pill(for text: String) -> CGRect {
        let digits = (text as NSString).size(withAttributes: [.font: font]).width
        let width = text.count == 1 ? height : max(height, ceil(digits) + 2 * sidePadding)
        return CGRect(
            x: dot.midX + fromTheDot.x, y: dot.midY + fromTheDot.y - height / 2, width: width, height: height
        )
    }

    /// `face`, a tab's plain face, with `count` cut into it: the glyph in the
    /// label's ink, the pill in the badge's pink, both baked for `traits`.
    /// `face` itself when there is nothing to count.
    public static func face(_ face: UIImage, count: Int, traits: UITraitCollection) -> UIImage {
        guard count > 0 else { return face }
        let text = BadgeCount.text(for: count)
        // The plain face's own room (an icon that leaves its box as it moves).
        let own = face.alignmentRectInsets
        let box = CGSize(width: face.size.width - own.left - own.right, height: face.size.height - own.top - own.bottom)
        // The same room whatever the count.
        let widest = pill(for: BadgeCount.widest)
        let air = UIEdgeInsets(
            top: max(own.top, -widest.minY).rounded(.up), left: own.left,
            bottom: own.bottom, right: max(own.right, widest.maxX - box.width).rounded(.up)
        )
        let pill = pill(for: text)
        let format = UIGraphicsImageRendererFormat(for: traits)
        format.opaque = false
        let size = CGSize(width: box.width + air.left + air.right, height: box.height + air.top + air.bottom)
        let image = UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let context = renderer.cgContext
            context.translateBy(x: air.left, y: air.top)
            face.withTintColor(.label.resolvedColor(with: traits), renderingMode: .alwaysOriginal)
                .draw(at: CGPoint(x: -own.left, y: -own.top))
            context.setBlendMode(.clear)
            fill(pill.insetBy(dx: -gap, dy: -gap), in: context)
            context.setBlendMode(.normal)
            TabGlyph.badgeTint.resolvedColor(with: traits).setFill()
            fill(pill, in: context)
            let digits = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: UIColor.white])
            // Centred on the digits' own height, not on the line's.
            digits.draw(at: CGPoint(
                x: pill.midX - digits.size().width / 2, y: pill.midY + font.capHeight / 2 - font.ascender
            ))
        }
        return image
            .withBaselineOffset(fromBottom: face.baselineOffsetFromBottom ?? 0)
            .withAlignmentRectInsets(air)
            .withRenderingMode(.alwaysOriginal)
    }

    /// What VoiceOver hears after the tab's name (#1196): an image tells it
    /// nothing. Nil with nothing to count.
    public static func accessibilityValue(for count: Int) -> String? {
        count > 0 ? "\(count) unread" : nil
    }

    private static func fill(_ rect: CGRect, in context: CGContext) {
        context.addPath(CGPath(
            roundedRect: rect, cornerWidth: rect.height / 2, cornerHeight: rect.height / 2, transform: nil
        ))
        context.fillPath()
    }
}
