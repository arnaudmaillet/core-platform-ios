import Testing
import UIKit
@testable import Feed

/// The full-screen page's caption (#3157): the words alone, on two lines at
/// most, a longer one cut there and ending with "…". The author's row under it
/// says the date.
@MainActor
struct SnapChromeCaptionTests {
    /// A realistic live-cell caption width (390pt cell − two `lg` insets).
    private let width: CGFloat = 358
    private static let long = "Weekend build log: rebuilt the pipeline end to end, found two race conditions that only reproduce on cold caches, and learned more about backpressure than I ever wanted to."
    private static let captions = [
        "Hi.", "Golden hour.", "New city, same habits.",
        "Rebuilt the whole deploy pipeline over a slow rainy weekend.", long,
    ]

    /// Two lines at most, whatever the caption's length and the width.
    /// Across widths, as a stand-in for Dynamic Type too: a larger caption
    /// font wraps a caption the way a narrower column does, and the
    /// composition measures at the font it draws in.
    @Test func theCaptionIsNeverTallerThanTwoLines() {
        for width: CGFloat in stride(from: 160, through: 400, by: 20) {
            for caption in Self.captions {
                let composed = SnapCaptionComposer.mediaPageCaption(caption, width: width)
                #expect((1...2).contains(SnapCaptionComposer.captionLineCount(composed, width: width)), "\(width): \(caption)")
            }
        }
        #expect(SnapCaptionComposer.mediaPageCaption("", width: width).length == 0)
    }

    /// A caption that fits is drawn whole: no ellipsis, no line of its own.
    @Test func aCaptionThatFitsIsDrawnWhole() {
        for caption in Self.captions where caption != Self.long {
            #expect(SnapCaptionComposer.mediaPageCaption(caption, width: width).string == caption)
        }
    }

    /// A long caption is cut on line two — the ellipsis un-clipped at its end —
    /// and the surviving text is a genuine prefix of the original.
    @Test func aLongCaptionIsCutOnLineTwo() {
        let composed = SnapCaptionComposer.mediaPageCaption(Self.long, width: width)
        #expect(composed.string.hasSuffix("…"))
        #expect(!composed.string.contains("\n"))
        #expect(SnapCaptionComposer.captionLineCount(composed, width: width) == 2)
        let head = String(composed.string.dropLast())
        #expect(!head.isEmpty && head.count < Self.long.count)
        #expect(Self.long.hasPrefix(head))
        // As much as holds: one more word would run onto a third line.
        let next = Self.long.dropFirst(head.count).prefix(while: { $0 == " " })
        let word = Self.long.dropFirst(head.count + next.count).prefix(while: { $0 != " " })
        let longer = NSMutableAttributedString(attributedString: composed)
        longer.append(NSAttributedString(
            string: String(next) + String(word), attributes: composed.attributes(at: 0, effectiveRange: nil)
        ))
        #expect(SnapCaptionComposer.captionLineCount(longer, width: width) > 2, "the cut left room on line two")
    }

    /// The GEOMETRY LOCK, per line: every line is one caption line tall.
    @Test func theCaptionsBlockIsWholeLines() {
        let line = SnapCaptionComposer.CaptionRegister.lineHeight
        for (caption, lines) in [("Golden hour.", 1), (Self.captions[3], 2), (Self.long, 2)] {
            let height = SnapCaptionComposer.mediaPageCaption(caption, width: width).boundingRect(
                with: CGSize(width: width, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin],
                context: nil
            ).height
            #expect(abs(height - CGFloat(lines) * line) < 0.5, "\(caption): \(height)")
        }
    }

    /// An unmeasured zero width: the bare caption.
    @Test func withoutAWidthTheCaptionIsUncut() {
        #expect(SnapCaptionComposer.mediaPageCaption(Self.long, width: 0).string == Self.long)
    }

    /// (#1697, #1708, #2012): the caption is one text style below the body
    /// (`.subheadline`) in the app's standard white, its ellipsis included.
    @Test func theCaptionIsSmallerThanTheBodyAndWhite() throws {
        let composed = SnapCaptionComposer.mediaPageCaption(Self.long, width: width)
        for index in [0, composed.length - 1] {
            let font = try #require(composed.attribute(.font, at: index, effectiveRange: nil) as? UIFont)
            #expect(font.pointSize == UIFont.appFont(forTextStyle: .subheadline).pointSize, "not the subheadline register")
            #expect(font.pointSize < UIFont.appFont(forTextStyle: .body).pointSize, "the caption is not smaller than the body")
            let ink = try #require(composed.attribute(.foregroundColor, at: index, effectiveRange: nil) as? UIColor)
            var white: CGFloat = 0, alpha: CGFloat = 0
            ink.getWhite(&white, alpha: &alpha)
            #expect(white == 1 && alpha == 1, "the caption is not white: \(white), \(alpha)")
        }
    }
}
