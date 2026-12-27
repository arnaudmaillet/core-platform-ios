import DesignSystem
import EmoteKit
import UIKit

/// The full-screen page's caption typography (#2521, out of `SnapChromeView`):
/// its register, its attributes and its cut to two lines, shared by the live page and the flight's replica.
@MainActor
enum SnapCaptionComposer {
    /// The caption's register over the media, on every snap feed (#1697,
    /// #1708, the owner): one text style below the body (`.subheadline`).
    ///
    /// ⚠️ WHITE, NO GREY (#2012, the owner 2026-11-01): the app's standard
    /// text white over media — the subtitle zone's, the band's, a card's —
    /// FIXED, not the dynamic `.label` (black in light mode). A grey fails
    /// AA's 4.5 : 1 over a bright picture under the scrim, and reads dimmer
    /// than the comments around it.
    enum CaptionRegister {
        static let textStyle: UIFont.TextStyle = .subheadline
        static let ink = UIColor.white
        /// Every line ~20 pt (#3044).
        static let baseLineHeight: CGFloat = 20

        /// The locked line height: `baseLineHeight`, following Dynamic Type up
        /// to the app's ceiling, as the font does, never under the font's own.
        static var lineHeight: CGFloat {
            max(UIFont.appFont(forTextStyle: textStyle).lineHeight, UIFontMetrics(forTextStyle: textStyle)
                .scaledValue(for: baseLineHeight, compatibleWith: TextSizeCeiling.currentTraits))
        }
    }

    /// The bucket the caption's emotes are drawn at on a `scale` screen,
    /// before any caption is laid out: the label's estimate for the
    /// register's font (`EmoteLabel.emotePixelSide(for:scale:)`). What a
    /// flight's take-off warm asks for when no page has drawn one yet (#2580).
    static func emotePixelSide(scale: CGFloat) -> Int {
        EmoteLabel.emotePixelSide(for: UIFont.appFont(forTextStyle: CaptionRegister.textStyle), scale: scale)
    }

    /// The caption's attributes.
    /// The text shadow lives here (an `NSShadow` drawn WITH the glyphs)
    /// rather than as a `CALayer` shadow: a layer shadow on a full-width
    /// label has no `shadowPath` and costs an offscreen pass every scrolled
    /// frame.
    private static var captionAttributes: [NSAttributedString.Key: Any] {
        [
            .font: UIFont.appFont(forTextStyle: CaptionRegister.textStyle),
            .foregroundColor: CaptionRegister.ink,
            .shadow: captionTextShadow,
            .paragraphStyle: captionParagraphStyle,
        ]
    }

    /// The caption's soft text shadow over the media: half-black, a 3 pt
    /// blur, no offset. Worn too by the carousel's page counter, which has no
    /// plate since #2326. A new one each time: `NSShadow` is mutable.
    static var captionTextShadow: NSShadow {
        let shadow = NSShadow()
        shadow.shadowColor = UIColor.black.withAlphaComponent(0.5)
        shadow.shadowBlurRadius = 3
        shadow.shadowOffset = .zero
        return shadow
    }

    /// Pins the line height (min == max), so an emote or a font fallback never
    /// moves a line, and keeps WORD WRAPPING — never a truncating mode —
    /// because `boundingRect` refuses to wrap under `.byTruncating*` (it would
    /// report one line for any width); `mediaPageCaption` fits the text to two
    /// lines itself.
    private static var captionParagraphStyle: NSParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = CaptionRegister.lineHeight
        paragraph.maximumLineHeight = CaptionRegister.lineHeight
        paragraph.lineBreakMode = .byWordWrapping
        return paragraph
    }

    /// How many lines `string` occupies at `width` — the two-line contract's
    /// yardstick. A pure measurement (no label state), so `longestPrefix`
    /// can probe candidate renderings before committing one.
    static func captionLineCount(_ string: NSAttributedString, width: CGFloat) -> Int {
        guard width > 0, string.length > 0 else { return 0 }
        // No `.usesFontLeading`: the caption's paragraph style already locks
        // every line box to one height, so the measured height is a clean
        // multiple of it.
        let height = string.boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin],
            context: nil
        ).height
        return max(1, Int((height / CaptionRegister.lineHeight).rounded()))
    }

    /// THE MEDIA PAGE'S CAPTION (#3157): the words alone, over the author's
    /// row, which carries the date — none, one or two lines, a longer one
    /// ending with "…". The label cannot cut it itself: its lines wrap
    /// (`captionParagraphStyle`), and a wrapped text loses its end unmarked.
    static func mediaPageCaption(_ caption: String, width: CGFloat) -> NSAttributedString {
        let whole = markedCaption(caption)
        guard width > 0, whole.length > 0, !fitsTwoLines(whole, width: width) else { return whole }
        return longestPrefix(
            of: whole, width: width, ending: NSAttributedString(string: "…", attributes: captionAttributes)
        )
    }

    /// The caption's glyphs, its emotes marked and its `@handle`s and `#tag`s
    /// in semibold, white like the rest over the media (#524) — before
    /// anything is measured.
    private static func markedCaption(_ caption: String) -> NSAttributedString {
        let marked = NSMutableAttributedString(
            attributedString: EmoteText.attributedString(caption, attributes: captionAttributes)
        )
        marked.applyTextEntityStyle(.emphasis)
        return marked
    }

    private static func fitsTwoLines(_ string: NSAttributedString, width: CGFloat) -> Bool {
        captionLineCount(string, width: width) <= 2
    }

    /// The longest start of `caption` that holds on two lines with `ending`
    /// after it. A prefix's length grows the line count monotonically, so the
    /// largest that fits is the truncation point. Cut from the MARKED string,
    /// so the emotes a prefix keeps keep their marks.
    private static func longestPrefix(
        of caption: NSAttributedString, width: CGFloat, ending: NSAttributedString
    ) -> NSAttributedString {
        let characters = Array(caption.string)
        func candidate(prefixLength: Int) -> NSAttributedString {
            let prefix = String(characters[0..<prefixLength])
            let trimmed = prefix.trimmingCharacters(in: .whitespacesAndNewlines)
            let out = NSMutableAttributedString()
            if !trimmed.isEmpty, let range = prefix.range(of: trimmed) {
                out.append(caption.attributedSubstring(from: NSRange(range, in: prefix)))
            }
            out.append(ending)
            return out
        }
        var low = 0, high = characters.count, best = 0
        while low <= high {
            let mid = (low + high) / 2
            if fitsTwoLines(candidate(prefixLength: mid), width: width) {
                best = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return candidate(prefixLength: best)
    }
}
