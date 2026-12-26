import CoreGraphics
import CoreText
import Foundation

/// A heard text post's tile (#2952, the owner 2026-12-15): the 💬 face of the
/// post the map focuses grows into a wide, low tile of its own ratio showing
/// its first lines — no author line (its mark names a known author, #2925,
/// #2995), no counts, no "see more" (a tap opens the page). Every other text
/// post keeps its bubble: two lines on every text face would be a wall of
/// text.
///
/// - **Width**: `widthShare` of the screen's (~240 pt on a 402 pt iPhone),
///   35–45 characters a line.
/// - **Lines**: up to `maxLines` of the text page's type (the app's body,
///   #2149); the height follows the text, never empty room under it. More
///   than that: the last line ends in "…", a classic tail truncation (the
///   owner's device check, 2026-12-15: rather than a fade, `isTruncated`).
/// - **Short text** (one line, a few words, an emoji): one line in
///   `shortSize`, the tile narrowed to its content, never under `minWidth`.
/// - **A voice post** (#2204, under `-voice-posts`): the shared voice panel
///   on top, at most `voiceLines` of its words under it.
///
/// A tile is the placement's own shape at the first top tier
/// (`PlacementShape.Tile`): the neighbours make room as for the heard media
/// (#2811). Pure, the type's measure injected (`Measuring`).
struct MapTextTile: Sendable, Equatable, Hashable {
    /// Its size, in points.
    let width: Double
    let height: Double
    /// The type's size its lines are set in, in points.
    let fontSize: Double
    /// The lines it shows, as they break (at most `Rules.maxLines`), the
    /// last cut with "…" when the post says more.
    let lines: [String]
    /// Whether the last line is cut with "…": the post says more.
    let isTruncated: Bool
    /// One short line, centred in a tile narrowed to it.
    let isShort: Bool
    /// The shared voice panel on top (#2205).
    let hasVoice: Bool

    /// Its width over its height: ~2.8:1 at three lines.
    var ratio: Double { height > 0 ? width / height : 1 }
    /// The side of the square of its area: the placement's radius is half
    /// of it, as a top media's (`PlacementShape.halves`).
    var side: Double { (width * height).squareRoot() }
    /// What VoiceOver reads of it with the post (#2925): its shown lines.
    var shownWords: String { lines.joined(separator: " ") }

    /// The placement's shape for it (`PlacementShape.Tile`).
    var placement: PlacementShape.Tile {
        PlacementShape.Tile(aspect: ratio, side: side, corner: MapFaceShape.squareCorner)
    }

    /// The owner's numbers (2026-12-15), to be checked on the device.
    struct Rules: Sendable, Equatable {
        /// Its width at most, over the screen's.
        var widthShare = 0.6
        /// A short post's tile is never narrower.
        var minWidth = 120.0
        var maxLines = 3
        /// The text page's body (`UIFont.defaultPointSize(for: .body)`, 16
        /// on the app's scale B, #2149), set by the scene.
        var bodySize = 16.0
        /// A short post's one line.
        var shortSize = 20.0
        /// The words' room from the tile's sides, and from its top and
        /// bottom: three lines of 16 pt come to ~85 pt, two to ~66 pt.
        var sideInset = 14.0
        var endInset = 14.0
        /// More room under the last line of a tile whose bottom the speaker's
        /// cut opens (#3071): the cut reaches 23 pt up from it, 9 pt past
        /// `endInset`, and no word runs into it.
        var speakerRoom = 10.0
        /// The voice panel's height (#2329's 44 pt), the gap under it and
        /// the words a voice post shows beside it.
        var voicePanel = 44.0
        var voiceGap = 6.0
        var voiceLines = 2

        static let shipped = Rules()
    }

    /// The type's measure: what the tile's size is read from, and what its
    /// picture draws (`MapTextTileType`, Core Text; a fixed one in tests).
    protocol Measuring {
        /// One line's height in the system font of `size`.
        func lineHeight(size: Double) -> Double
        /// `text`'s width on one line.
        func width(of text: String, size: Double) -> Double
        /// `text` (one paragraph) broken into lines `width` wide.
        func lines(of text: String, size: Double, width: Double) -> [String]
    }

    /// The tile for `text` on a screen `screenWidth` wide; `hasVoice`, a
    /// voice post's (its words may be none); `hasSpeaker`, a post that sounds,
    /// whose speaker is cut into its bottom once heard — a voice post's does.
    /// Nil: nothing to show — no words and no voice.
    static func of(
        _ text: String, hasVoice: Bool = false, hasSpeaker: Bool = false, screenWidth: Double,
        rules: Rules = .shipped, measure: any Measuring
    ) -> MapTextTile? {
        let ends = 2 * rules.endInset + (hasVoice || hasSpeaker ? rules.speakerRoom : 0)
        let paragraphs = Self.paragraphs(of: text)
        let widest = Self.widest(screenWidth: screenWidth, rules: rules)
        let column = Self.column(screenWidth: screenWidth, rules: rules)
        guard column > 0 else { return nil }
        if hasVoice {
            let broken = paragraphs.flatMap { measure.lines(of: $0, size: rules.bodySize, width: column) }
            let shown = shownLines(
                broken, count: rules.voiceLines, size: rules.bodySize, column: column, measure: measure
            )
            let words = shown.isEmpty ? 0 : rules.voiceGap + Double(shown.count) * measure.lineHeight(size: rules.bodySize)
            return MapTextTile(
                width: widest, height: ends + rules.voicePanel + words, fontSize: rules.bodySize,
                lines: shown, isTruncated: broken.count > shown.count, isShort: false, hasVoice: true
            )
        }
        guard let first = paragraphs.first else { return nil }
        // A short post: one line in the larger size, the tile its width.
        if paragraphs.count == 1 {
            let wide = measure.width(of: first, size: rules.shortSize)
            if wide <= column {
                return MapTextTile(
                    width: min(max(wide + 2 * rules.sideInset, rules.minWidth), widest),
                    height: ends + measure.lineHeight(size: rules.shortSize), fontSize: rules.shortSize,
                    lines: [first], isTruncated: false, isShort: true, hasVoice: false
                )
            }
        }
        let broken = paragraphs.flatMap { measure.lines(of: $0, size: rules.bodySize, width: column) }
        let shown = shownLines(broken, count: rules.maxLines, size: rules.bodySize, column: column, measure: measure)
        let height = ends + Double(shown.count) * measure.lineHeight(size: rules.bodySize)
        // One line at the body's size (too long for the larger one): the
        // tile its width, as a short post's.
        let width = shown.count == 1
            ? min(max(measure.width(of: shown[0], size: rules.bodySize) + 2 * rules.sideInset, rules.minWidth), widest)
            : widest
        return MapTextTile(
            width: width, height: height, fontSize: rules.bodySize, lines: shown,
            isTruncated: broken.count > shown.count, isShort: false, hasVoice: false
        )
    }

    /// The first `count` of the `broken` lines; when there are more, the
    /// last one shown is cut at the column's end with "…" (`truncatedTail`).
    static func shownLines(
        _ broken: [String], count: Int, size: Double, column: Double, measure: any Measuring
    ) -> [String] {
        guard broken.count > count, count > 0 else { return Array(broken.prefix(count)) }
        let rest = broken[(count - 1)...].joined(separator: " ")
        return Array(broken.prefix(count - 1)) + [truncatedTail(rest, size: size, width: column, measure: measure)]
    }

    /// The tail truncation every label does (`.byTruncatingTail`): as much
    /// of `text` as fits `width` with "…" after it, cut at a character, the
    /// spaces before the "…" dropped. Pure: the measure's widths.
    static func truncatedTail(_ text: String, size: Double, width: Double, measure: any Measuring) -> String {
        let characters = Array(text)
        func line(_ count: Int) -> String {
            String(characters[..<count]).trimmingCharacters(in: .whitespaces) + ellipsis
        }
        // The longest prefix that fits with its "…": the width grows with it.
        var low = 0, high = characters.count
        while low < high {
            let middle = (low + high + 1) / 2
            if measure.width(of: line(middle), size: size) <= width { low = middle } else { high = middle - 1 }
        }
        return line(low)
    }

    /// The truncation's mark.
    static let ellipsis = "\u{2026}"

    /// The widest tile on a screen `screenWidth` wide, in points.
    static func widest(screenWidth: Double, rules: Rules = .shipped) -> Double {
        max((screenWidth * rules.widthShare).rounded(), rules.minWidth)
    }

    /// Its words' column at its widest: the voice panel's width too.
    static func column(screenWidth: Double, rules: Rules = .shipped) -> Double {
        widest(screenWidth: screenWidth, rules: rules) - 2 * rules.sideInset
    }

    /// The post's paragraphs, trimmed, blank ones gone: the map shows words,
    /// not the empty lines between them.
    static func paragraphs(of text: String) -> [String] {
        text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}

/// The tile's text as it grows out of the bubble (#2952): the face's springs
/// morph its size and shape; the words only come in over the last
/// part of it, so letters never stretch, and go first as it shrinks back.
/// The bubble's icon keeps its size on the face's short side and fades out
/// as the face widens. Pure: the shader's `textTile` branch is its twin.
enum MapTextTileFade {
    /// The growth past which the words fade in, and the icon's fade.
    static let textFrom = 0.6
    static let iconFrom = 1.2
    static let iconTo = 1.8

    /// How far `aspect` (the face's width over its height now) has gone
    /// from the bubble (1) to the tile (`ratio`): 0…1, through its log, so
    /// 4:5 and 5:4 are as far from the square.
    static func growth(aspect: Double, ratio: Double) -> Double {
        guard ratio > 1.0001, aspect > 0 else { return aspect >= ratio ? 1 : 0 }
        return min(max(log(aspect) / log(ratio), 0), 1)
    }

    /// How much of the words shows at `growth`: none before `textFrom`, all
    /// at 1, eased.
    static func text(growth: Double) -> Double {
        smooth((growth - textFrom) / (1 - textFrom))
    }

    /// How much of the bubble's icon shows on a face of `aspect`: whole up
    /// to `iconFrom`, none past `iconTo` — on any bubble, so a tile that is
    /// not the one wearing the words (the face being left) loses it too.
    static func icon(aspect: Double) -> Double {
        let long = aspect >= 1 ? aspect : 1 / max(aspect, 1e-4)
        return 1 - smooth((long - iconFrom) / (iconTo - iconFrom))
    }

    /// Under Reduce Motion (#2952): the morph is the face's size, kept; the
    /// words cross-fade in time — `crossFade` seconds from none to all.
    static let crossFade = 0.25

    /// One frame's step of the words' share toward `target`: there at once,
    /// or under Reduce Motion `elapsed` seconds' worth of `crossFade`.
    static func step(_ share: Double, toward target: Double, elapsed: Double, reducesMotion: Bool) -> Double {
        guard reducesMotion else { return target }
        let reach = max(elapsed, 0) / crossFade
        return share < target ? min(share + reach, target) : max(share - reach, target)
    }

    private static func smooth(_ value: Double) -> Double {
        let unit = min(max(value, 0), 1)
        return unit * unit * (3 - 2 * unit)
    }
}

/// The tile's type, measured by Core Text: the system font (the app's body
/// is the system font, `UIFont.appFont`), no UIKit, any thread.
struct MapTextTileType: MapTextTile.Measuring {
    static func font(size: Double) -> CTFont {
        CTFontCreateUIFontForLanguage(.system, CGFloat(size), nil)
            ?? CTFontCreateWithName("Helvetica" as CFString, CGFloat(size), nil)
    }

    static func attributed(_ text: String, size: Double, ink: CGColor? = nil) -> NSAttributedString {
        var attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font(size: size),
        ]
        if let ink { attributes[NSAttributedString.Key(kCTForegroundColorAttributeName as String)] = ink }
        return NSAttributedString(string: text, attributes: attributes)
    }

    func lineHeight(size: Double) -> Double {
        let font = Self.font(size: size)
        return Double(CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font))
    }

    func width(of text: String, size: Double) -> Double {
        let line = CTLineCreateWithAttributedString(Self.attributed(text, size: size))
        return CTLineGetTypographicBounds(line, nil, nil, nil)
    }

    func lines(of text: String, size: Double, width: Double) -> [String] {
        let attributed = Self.attributed(text, size: size)
        let typesetter = CTTypesetterCreateWithAttributedString(attributed)
        let whole = attributed.length
        let string = attributed.string as NSString
        var lines: [String] = []
        var start = 0
        while start < whole {
            let count = max(CTTypesetterSuggestLineBreak(typesetter, start, width), 1)
            let line = string.substring(with: NSRange(location: start, length: min(count, whole - start)))
            lines.append(line.trimmingCharacters(in: .whitespaces))
            start += count
        }
        return lines.filter { !$0.isEmpty }
    }
}
