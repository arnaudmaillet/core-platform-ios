import Testing
import UIKit
@testable import DesignSystem

/// A FRIEND'S NAME AND THE TWO PEOPLE AFTER IT (#2603): the glyph after the
/// name, on its baseline, never cut; the name gives way; arrivals and
/// departures fade; VoiceOver reads ", friend".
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

    /// The accent as text by default (choice 1): its Increased Contrast value
    /// under Increased Contrast.
    @Test func theInkIsTheAccentWithItsContrastValue() {
        let label = makeLabel()
        label.traitOverrides.userInterfaceStyle = .light
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 100))
        window.addSubview(label)
        defer { label.removeFromSuperview(); window.isHidden = true }
        label.updateTraitsIfNeeded()
        let regular = label.debugGlyphInk
        label.traitOverrides.accessibilityContrast = .high
        label.updateTraitsIfNeeded()
        let high = label.debugGlyphInk
        #expect(regular != high, "Increased Contrast left the ink as it was")
        #expect(regular == Palette.friendsMark.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)))
    }

    /// ⚠️ THE INK IS BAKED (a bitmap, not a symbol), so no tint and no glass vibrancy
    /// reaches it: drawn with a red tint, the glyph's pixels are the ink's.
    @Test func theInkIsBakedIntoTheGlyph() throws {
        let label = makeLabel()
        label.markInk = UIColor(red: 0, green: 0.9, blue: 0.96, alpha: 1)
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
        for index in 0..<(Int(size.width) * Int(size.height) * 4) where data[index * 4 + 3] > 200 {
            let (r, g, b) = (data[index * 4], data[index * 4 + 1], data[index * 4 + 2])
            if r < 60 && g > 180 && b > 180 { cyan += 1 } else if r > 180 && g < 60 && b < 60 { red += 1 }
        }
        #expect(cyan > 0 && red == 0, "the glyph took the tint: \(cyan) cyan, \(red) red pixels")
    }
}

