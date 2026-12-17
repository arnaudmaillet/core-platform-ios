import UIKit

/// Where a cap cuts a row's WHOLE caption (#2985): the hero's live twin
/// (`PostGridWordsFlightCard`) draws the caption whole, once, and each end's
/// cut — the list's "… Show more", the page's "… See more" (#2844) — is a
/// part laid over it: the words past the cut hidden under the window's
/// ground, the affordance written where the row writes it.
struct PostGridWordsCut: Equatable {
    /// The cut line's run past the last word the cap keeps, to the column's
    /// end, in the card's space: what the cap hides on that line.
    let lineTail: CGRect
    /// Every line under the cut line, to the caption's foot.
    let below: CGRect
    /// Where "… title" starts: right after the last word kept.
    let tailOrigin: CGPoint
    /// The cut line's index and the cut's x, to order two cuts: the one
    /// further on shows more of the post.
    let line: Int
    let x: CGFloat

    /// Whether this cut keeps more of the caption than `other`.
    func showsMore(than other: PostGridWordsCut?) -> Bool {
        guard let other else { return false }
        return line > other.line || (line == other.line && x > other.x + 0.5)
    }
}

extension PostGridListRowCell {
    /// Where a cap of `lines`, ending in "… `title`", cuts this row's caption
    /// as it is laid out now (whole); nil when the caption fits in `lines`.
    ///
    /// The prefix is `truncated`'s, the very composition the row draws, so
    /// the affordance lands where the row writes it. Measured with TextKit at
    /// the label's width, the engine every caption measure here uses
    /// (`lineCount`): a prefix breaks its lines where the whole caption does.
    func wordsCut(atLines lines: Int, title: String) -> PostGridWordsCut? {
        let font = captionLabel.font ?? .appFont(forTextStyle: .body)
        let width = captionLabel.bounds.width
        let whole = Self.plain(fullCaption, font: font)
        guard lines > 0, width > 0, Self.lineCount(whole, width: width) > lines else { return nil }
        let composed = Self.truncated(fullCaption, font: font, width: width, capLines: lines, title: title)
        let affordance = (Self.ellipsis as NSString).length + (title as NSString).length
        let kept = max(0, composed.text.length - affordance)
        let layout = WordsLayout(whole, width: width)
        guard let cut = layout.cut(afterCharacters: kept) else { return nil }
        let drawnTop = max(0, (captionLabel.bounds.height - layout.usedHeight) / 2)
        let lineRect = cut.line.offsetBy(dx: 0, dy: drawnTop)
        let tail = CGRect(x: cut.x, y: lineRect.minY, width: width - cut.x, height: lineRect.height)
        let foot = layout.usedHeight + drawnTop
        let below = CGRect(x: 0, y: lineRect.maxY, width: width, height: max(0, foot - lineRect.maxY))
        return PostGridWordsCut(
            lineTail: captionLabel.convert(tail, to: card),
            below: captionLabel.convert(below, to: card),
            tailOrigin: captionLabel.convert(CGPoint(x: cut.x, y: lineRect.minY), to: card),
            line: cut.index, x: cut.x
        )
    }

    /// "… `title`" as the row writes it after a cut (`truncated`).
    func cutAffordance(title: String) -> NSAttributedString {
        let font = captionLabel.font ?? .appFont(forTextStyle: .body)
        let tail = NSMutableAttributedString(string: Self.ellipsis, attributes: Self.attributes(font: font))
        tail.append(NSAttributedString(string: title, attributes: [.font: font, .foregroundColor: UIColor.tintColor]))
        return tail
    }

    /// Every view of the card under the caption — the showcase, the closing
    /// line: the foot that rides each end's cut.
    var wordsFoot: [UIView] {
        let captionFoot = captionLabel.frame.maxY - 0.5
        return card.subviews.filter { !$0.isHidden && $0 !== captionLabel && $0.frame.minY >= captionFoot }
    }
}

/// A caption laid out with TextKit at a width, for where a cut falls.
private struct WordsLayout {
    let manager = NSLayoutManager()
    let container: NSTextContainer
    let storage: NSTextStorage

    init(_ text: NSAttributedString, width: CGFloat) {
        storage = NSTextStorage(attributedString: text)
        container = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        storage.addLayoutManager(manager)
        manager.addTextContainer(container)
        manager.ensureLayout(for: container)
    }

    var usedHeight: CGFloat { manager.usedRect(for: container).height }

    /// The line the `kept`th character ends on, its index, and the x right
    /// after it — or the line's start when nothing is kept.
    func cut(afterCharacters kept: Int) -> (line: CGRect, index: Int, x: CGFloat)? {
        guard manager.numberOfGlyphs > 0 else { return nil }
        let character = max(0, min(kept, storage.length) - 1)
        let glyph = manager.glyphIndexForCharacter(at: character)
        var range = NSRange()
        let line = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &range)
        let last = manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
        let x = kept == 0 ? line.minX : last.maxX
        return (line, lineIndex(of: glyph), x)
    }

    private func lineIndex(of glyph: Int) -> Int {
        var index = 0
        var cursor = 0
        while cursor < manager.numberOfGlyphs {
            var range = NSRange()
            _ = manager.lineFragmentRect(forGlyphAt: cursor, effectiveRange: &range)
            if NSLocationInRange(glyph, range) { return index }
            index += 1
            cursor = NSMaxRange(range)
        }
        return index
    }
}
