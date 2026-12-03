import Testing
import UIKit
@testable import DesignSystem

/// A FRIEND'S NAME AND THE TWO PEOPLE AFTER IT (#2603): the glyph after the
/// name, on its baseline, never cut, in the name's own ink (#2656); the name
/// gives way; arrivals and departures fade; VoiceOver reads ", friend".
@MainActor
struct FriendsNameLabelTests {
    static let longName = String(String(repeating: "Alexandra Martin-Delacroix ", count: 3).prefix(60))

    private func makeLabel(
        _ name: String = "Ada Lovelace", width: CGFloat? = nil, mark: PersonRelationMark = .friends,
        size: UIContentSizeCategory = .large, style: UIFont.TextStyle = .headline
    ) -> FriendsNameLabel {
        let label = FriendsNameLabel()
        label.traitOverrides.preferredContentSizeCategory = size
        label.font = .preferredFont(forTextStyle: style, compatibleWith: UITraitCollection(preferredContentSizeCategory: size))
        label.lineBreakMode = .byTruncatingTail
        label.text = name
        label.setMark(mark, animated: false)
        let fitting = label.intrinsicContentSize
        label.frame = CGRect(x: 0, y: 0, width: width ?? fitting.width, height: ceil(fitting.height))
        label.layoutIfNeeded()
        return label
    }

    /// The glyph's ink rows in its own image, top and bottom, in points:
    /// drawn into a bitmap of a known layout (RGBA, 8 bits), alpha read.
    private func inkRows(_ image: UIImage) -> (top: CGFloat, bottom: CGFloat)? {
        let scale: CGFloat = 4
        let width = Int(ceil(image.size.width * scale)), height = Int(ceil(image.size.height * scale))
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.preferredRange = .standard
        let drawn = UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.withTintColor(.black, renderingMode: .alwaysOriginal).draw(at: .zero)
        }
        guard let source = drawn.cgImage,
              let context = CGContext(
                  data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data?.bindMemory(to: UInt8.self, capacity: width * height * 4) else { return nil }
        var top: Int?, bottom: Int?
        for y in 0..<height {
            for x in 0..<width where data[(y * width + x) * 4 + 3] > 128 {
                top = top ?? y
                bottom = y
                break
            }
        }
        guard let top, let bottom else { return nil }
        return (CGFloat(top) / scale, CGFloat(bottom + 1) / scale)
    }

    // MARK: - The drawing

    /// Its ink about the name's cap height, drawn from the name's own font,
    /// its box no taller than
    /// the name's line, and standing a little below the name's baseline
    /// (`opticalDrop`): at 13, 15 and 17 pt.
    @Test(arguments: [CGFloat(13), 15, 17])
    func theGlyphIsTheCapHeightOnTheBaseline(_ pointSize: CGFloat) throws {
        let label = FriendsNameLabel()
        label.font = .systemFont(ofSize: pointSize, weight: .semibold)
        label.text = "Ada"
        label.setMark(.friends, animated: false)
        label.frame = CGRect(origin: .zero, size: label.intrinsicContentSize)
        label.layoutIfNeeded()
        let image = try #require(label.debugGlyphImage)
        let ink = try #require(inkRows(image))
        let inkHeight = ink.bottom - ink.top
        let cap = label.font.capHeight
        #expect(inkHeight >= cap * 0.9 && inkHeight <= cap * 1.25,
                "ink \(inkHeight) pt (\(ink)) vs cap height \(cap) at \(pointSize) pt (image \(image.size))")
        #expect(image.size.height <= label.font.lineHeight + 0.5, "the glyph is taller than the line")
        let frame = label.debugGlyphFrame
        let top = ((label.bounds.height - ceil(label.font.lineHeight)) / 2).rounded(.down)
        let baseline = top + label.font.ascender
        let standsOn = frame.maxY - (label.debugGlyphBaselineOffset ?? 0)
        let drop = label.font.pointSize * FriendsNameLabel.opticalDrop
        #expect(abs(standsOn - (baseline + drop)) <= 0.5,
                "the glyph stands on \(standsOn), \(drop) pt below the baseline \(baseline) expected")
    }

    /// 4 pt after the name's last glyph, on the same line; the line is no
    /// taller for it.
    @Test func theGlyphFollowsTheNameAndTheLineKeepsItsHeight() {
        let plain = makeLabel(mark: .none)
        let marked = makeLabel()
        #expect(abs(marked.intrinsicContentSize.height - plain.intrinsicContentSize.height) < 0.01, "the mark made the line taller")
        let gap = marked.debugGlyphFrame.minX - marked.debugNameRect.maxX
        #expect(abs(gap - FriendsNameLabel.gap) < 1, "the gap is \(gap)")
        #expect(marked.intrinsicContentSize.width > plain.intrinsicContentSize.width + FriendsNameLabel.gap,
                "the label's width leaves out the glyph")
        #expect(!plain.debugShowsGlyph && plain.debugGlyphFrame == .null)
    }

    /// Nothing for anyone but a friend: no glyph and no room held — the
    /// label is the plain label's width.
    @Test func anyoneElseHoldsNoRoom() {
        let plain = UILabel()
        plain.font = .preferredFont(forTextStyle: .headline)
        plain.text = "Ada Lovelace"
        let unmarked = makeLabel(mark: .none)
        #expect(abs(unmarked.intrinsicContentSize.width - plain.intrinsicContentSize.width) < 0.5)
    }

    /// ⚠️ NEVER CUT: a 60-character name at the largest text size, in a
    /// narrow label, truncates at its tail; the glyph keeps its size, inside
    /// the label, after the name.
    @Test(arguments: [UIContentSizeCategory.large, .accessibilityExtraExtraExtraLarge])
    func aLongNameTruncatesAndTheGlyphStaysWhole(_ size: UIContentSizeCategory) throws {
        let narrow = makeLabel(Self.longName, width: 200, size: size)
        #expect(narrow.debugNameIsTruncated, "a 60-character name fit 200 pt")
        let glyph = narrow.debugGlyphFrame
        let image = try #require(narrow.debugGlyphImage)
        #expect(abs(glyph.width - image.size.width) < 0.01 && abs(glyph.height - image.size.height) < 0.01)
        #expect(glyph.maxX <= narrow.bounds.maxX + 0.5, "the glyph runs out of the label: \(glyph)")
        #expect(glyph.minX >= narrow.debugNameRect.maxX, "the glyph overlaps the name")
    }

    /// A suffix (the caption row's " · 2h") is drawn after the glyph and
    /// never truncated: the name gives way.
    @Test func theNameGivesWayNotTheSuffix() {
        let label = FriendsNameLabel()
        label.font = .preferredFont(forTextStyle: .footnote)
        label.setName(Self.longName, suffix: " · 2h")
        label.setMark(.friends, animated: false)
        label.frame = CGRect(x: 0, y: 0, width: 180, height: 20)
        label.layoutIfNeeded()
        #expect(label.text == Self.longName + " · 2h")
        #expect(label.name == Self.longName)
        #expect(label.debugNameIsTruncated)
        let suffixWidth = (" · 2h" as NSString).size(withAttributes: [.font: label.font as Any]).width
        #expect(label.debugGlyphFrame.maxX + suffixWidth <= label.bounds.maxX + 1, "the suffix has no room after the glyph")
    }

    /// Right to left, "after the name" is its left.
    @Test func rightToLeftTheGlyphIsOnTheLeft() {
        let label = FriendsNameLabel()
        label.semanticContentAttribute = .forceRightToLeft
        label.font = .preferredFont(forTextStyle: .headline)
        label.text = "Ada Lovelace"
        label.setMark(.friends, animated: false)
        label.frame = CGRect(origin: .zero, size: label.intrinsicContentSize)
        label.layoutIfNeeded()
        #expect(label.debugGlyphFrame.maxX <= label.debugNameRect.minX + 0.5)
    }

    /// A wrapped name carries the glyph after its last line.
    @Test func aWrappedNameCarriesTheGlyphOnItsLastLine() {
        let label = FriendsNameLabel()
        label.font = .preferredFont(forTextStyle: .title2)
        label.numberOfLines = 2
        label.text = Self.longName
        label.setMark(.friends, animated: false)
        label.frame = CGRect(x: 0, y: 0, width: 220, height: 0)
        label.frame.size.height = label.sizeThatFits(CGSize(width: 220, height: CGFloat.greatestFiniteMagnitude)).height
        label.layoutIfNeeded()
        let glyph = label.debugGlyphFrame
        #expect(glyph.midY > label.bounds.midY, "the glyph is not on the last line: \(glyph) in \(label.bounds)")
        #expect(glyph.maxX <= label.bounds.maxX + 0.5)
    }

    // MARK: - Animated, never a cut

    /// On screen, an arrival and a departure fade (0.2 s); off screen, or
    /// `animated: false` (a reused cell), the final state is drawn at once.
    @Test func changesOnScreenFadeAndAFreshFillDrawsAtOnce() {
        let label = makeLabel(mark: .none)
        label.setMark(.friends, animated: true)
        #expect(!label.debugIsFading, "a label off screen faded")
        #expect(label.debugGlyphAlpha == 1)
        label.setMark(.none, animated: false)

        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 100))
        window.addSubview(label)
        defer { label.removeFromSuperview(); window.isHidden = true }
        label.setMark(.friends, animated: true)
        #expect(label.debugIsFading, "the arrival was a cut")
        #expect(label.debugShowsGlyph, "the name did not make room at once")
        label.setMark(.none, animated: true)
        #expect(label.debugIsFading, "the departure was a cut")
        #expect(label.debugShowsGlyph, "the glyph left before its fade")
        // A reused cell, filled afresh with a known relation.
        label.setMark(.friends, animated: false)
        #expect(!label.debugIsFading)
        #expect(label.debugGlyphAlpha == 1 && label.debugShowsGlyph)
        label.setMark(.none, animated: false)
        #expect(!label.debugShowsGlyph)
    }

    // MARK: - VoiceOver

    /// "Alexandra Martin, friend" — and nothing else for anyone else. The
    /// glyph is not an element of its own.
    @Test func voiceOverReadsFriendAfterTheName() {
        let friend = makeLabel("Alexandra Martin")
        #expect(friend.accessibilityLabel == "Alexandra Martin, friend")
        #expect(friend.spokenName == "Alexandra Martin, friend")
        #expect(friend.subviews.allSatisfy { !$0.isAccessibilityElement })
        let other = makeLabel("Alexandra Martin", mark: .none)
        #expect(other.accessibilityLabel == "Alexandra Martin")
        let captioned = FriendsNameLabel()
        captioned.setName("Alexandra Martin", suffix: " · 2h")
        captioned.setMark(.friends, animated: false)
        #expect(captioned.accessibilityLabel == "Alexandra Martin, friend · 2h")
        #expect(PersonRelationMark.none.spoken("Ada") == "Ada")
    }

    // MARK: - The ink

    /// The glyph's solid pixels (its densest alpha, the edges left out),
    /// averaged and un-premultiplied (0–255 per channel), nil for none:
    /// drawn into a bitmap of a known layout (RGBA, 8 bits).
    private func averageInk(_ image: CGImage) -> (red: Int, green: Int, blue: Int, alpha: Int)? {
        let (width, height) = (image.width, image.height)
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data?.bindMemory(to: UInt8.self, capacity: width * height * 4) else { return nil }
        let pixels = 0..<(width * height)
        guard let solid = pixels.map({ Int(data[$0 * 4 + 3]) }).max(), solid > 0 else { return nil }
        var sums = (0, 0, 0), count = 0
        for index in pixels where Int(data[index * 4 + 3]) == solid {
            sums = (sums.0 + Int(data[index * 4]), sums.1 + Int(data[index * 4 + 1]), sums.2 + Int(data[index * 4 + 2]))
            count += 1
        }
        let unpremultiplied = { (sum: Int) in Int((Double(sum) / Double(count) * 255 / Double(solid)).rounded()) }
        return (unpremultiplied(sums.0), unpremultiplied(sums.1), unpremultiplied(sums.2), solid)
    }

    /// Whether `image`'s solid pixels are `color` at `markOpacity`, to
    /// within a rounding.
    private func isInked(_ image: CGImage?, _ color: UIColor) -> Bool {
        guard let image, let ink = averageInk(image) else { return false }
        var (red, green, blue, alpha) = (CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0))
        guard color.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return false }
        let expected = [red, green, blue, alpha * FriendsNameLabel.markOpacity].map { Int(($0 * 255).rounded()) }
        return zip([ink.red, ink.green, ink.blue, ink.alpha], expected).allSatisfy { abs($0 - $1) <= 4 }
    }

    /// The mark's ink for a name in `color`: the name's at `markOpacity`.
    private func markInk(_ color: UIColor, _ label: FriendsNameLabel) -> UIColor {
        let name = color.resolvedColor(with: label.traitCollection)
        return name.withAlphaComponent(name.cgColor.alpha * FriendsNameLabel.markOpacity)
    }

    /// ⚠️ THE GLYPH WEARS THE NAME'S INK (#2656): the label's `textColor`,
    /// resolved for its appearance and contrast — the default `label`
    /// black on a light page, white on a dark one — at `markOpacity`, a
    /// secondary mark (the owner's device check, 2026-12-02).
    @Test func theInkIsTheNamesTextColor() {
        let label = makeLabel()
        label.traitOverrides.userInterfaceStyle = .light
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 100))
        window.addSubview(label)
        defer { label.removeFromSuperview(); window.isHidden = true }
        label.updateTraitsIfNeeded()
        label.layoutIfNeeded()
        #expect(label.debugGlyphInk == markInk(label.textColor, label))
        #expect(isInked(label.debugShownGlyph, .black), "the mark is not the name's black on a light page")
        label.traitOverrides.userInterfaceStyle = .dark
        label.updateTraitsIfNeeded()
        label.layoutIfNeeded()
        #expect(label.debugGlyphInk == markInk(label.textColor, label))
        #expect(isInked(label.debugShownGlyph, .white), "the mark is not the name's white on a dark page")
        label.traitOverrides.accessibilityContrast = .high
        label.updateTraitsIfNeeded()
        #expect(label.debugGlyphInk == markInk(label.textColor, label))
    }

    /// A host that changes the name's ink (the hero header's blend, white
    /// over media) carries the mark along: the bitmap shown is drawn again
    /// in the new `textColor`, without the host touching the mark.
    @Test func theInkFollowsAChangeOfTextColor() {
        let label = makeLabel()
        let first = UIColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1)
        label.textColor = first
        label.layoutIfNeeded()
        #expect(isInked(label.debugShownGlyph, first), "the mark did not take the name's colour")
        label.textColor = .white
        label.layoutIfNeeded()
        #expect(isInked(label.debugShownGlyph, .white), "the mark kept its old ink after the name's changed")
        #expect(label.debugGlyphInk == markInk(.white, label))
    }

    /// ⚠️ THE INK IS BAKED (a bitmap, not a symbol), so no tint and no glass vibrancy
    /// reaches it: drawn with a red tint, the glyph's pixels are the ink's.
    @Test func theInkIsBakedIntoTheGlyph() throws {
        let label = makeLabel()
        label.textColor = UIColor(red: 0, green: 0.9, blue: 0.96, alpha: 1)
        label.layoutIfNeeded()
        let image = try #require(label.debugGlyphImage)
        let size = CGSize(width: ceil(image.size.width), height: ceil(image.size.height))
        let context = try #require(CGContext(
            data: nil, width: Int(size.width) * 2, height: Int(size.height) * 2, bitsPerComponent: 8,
            bytesPerRow: Int(size.width) * 8, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        UIGraphicsPushContext(context)
        context.scaleBy(x: 2, y: 2)
        let view = UIImageView(image: image)
        view.tintColor = .red
        view.frame = CGRect(origin: .zero, size: size)
        view.layer.render(in: context)
        UIGraphicsPopContext()
        let data = try #require(context.data?.bindMemory(to: UInt8.self, capacity: Int(size.width * size.height) * 16))
        var cyan = 0, red = 0
        // The mark is at `markOpacity`: its solid pixels' alpha is about
        // 140, their colour premultiplied by it.
        for index in 0..<(Int(size.width) * Int(size.height) * 4) where data[index * 4 + 3] > 100 {
            let alpha = Int(data[index * 4 + 3])
            let (r, g, b) = (Int(data[index * 4]) * 255 / alpha, Int(data[index * 4 + 1]) * 255 / alpha, Int(data[index * 4 + 2]) * 255 / alpha)
            if r < 60 && g > 180 && b > 180 { cyan += 1 } else if r > 180 && g < 60 && b < 60 { red += 1 }
        }
        #expect(cyan > 0 && red == 0, "the glyph took the tint: \(cyan) cyan, \(red) red pixels")
    }
}

