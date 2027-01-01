import Testing
import UIKit
@testable import DesignSystem

/// The Messages tab's count, cut into its glyph (#3258).
@MainActor
struct TabCountBadgeTests {
    private static let counts = [3, 12, 150]
    private let traits = UITraitCollection { $0.displayScale = 3; $0.userInterfaceStyle = .light }

    private func plain(selected: Bool) throws -> UIImage {
        let glyph = TabGlyph.messages
        let box = try #require(glyph.symbol(selected: selected, badged: true).image(TabGlyph.symbolConfiguration))
        let symbol = try #require(glyph.symbol(selected: selected, badged: false).image(TabGlyph.symbolConfiguration))
        return TabFaces.template(symbol, inBox: box.size, baseline: box.baselineOffsetFromBottom ?? 0)
    }

    /// The image's alpha at a point of the glyph's box.
    private func alpha(_ image: UIImage, _ x: CGFloat, _ y: CGFloat) -> CGFloat {
        let insets = image.alignmentRectInsets
        return TabAvatarBadge.alpha(of: image, at: CGPoint(x: x + insets.left, y: y + insets.top))
    }

    @Test func aBadgeWritesNinetyNinePlusPastNinetyNine() {
        #expect([1, 10, 99, 100, 4000].map(BadgeCount.text(for:)) == ["1", "10", "99", "99+", "99+"])
        #expect(BadgeCount.widest == "99+")
    }

    @Test func nothingToCountLeavesTheFaceAsItIs() throws {
        let face = try plain(selected: false)
        #expect(TabCountBadge.face(face, count: 0, traits: traits) === face)
        #expect(TabCountBadge.accessibilityValue(for: 0) == nil)
        #expect(TabCountBadge.accessibilityValue(for: 150) == "150 unread", "VoiceOver hears the whole number")
    }

    /// ⚠️ ONE BOX FOR EVERY STATE: what the bar lays out is the plain face's
    /// box, on its baseline, whatever the count.
    @Test(arguments: [false, true])
    func theBarLaysOutThePlainFacesBox(_ selected: Bool) throws {
        let face = try plain(selected: selected)
        let counted = Self.counts.map { TabCountBadge.face(face, count: $0, traits: traits) }
        for image in counted {
            let insets = image.alignmentRectInsets
            #expect(abs(image.size.width - insets.left - insets.right - face.size.width) < 0.01)
            #expect(abs(image.size.height - insets.top - insets.bottom - face.size.height) < 0.01)
            #expect(abs((image.baselineOffsetFromBottom ?? 0) - insets.bottom - (face.baselineOffsetFromBottom ?? 0)) < 0.01)
            #expect(image.renderingMode == .alwaysOriginal)
        }
        #expect(Set(counted.map(\.size.width)).count == 1, "the image changes size with its count")
        // ⚠️ The bar widens every item to its widest image, room included: no
        // wider than the title under it, or the bar itself grows.
        let title = ("Messages" as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: 10, weight: .medium)])
        #expect(counted[0].size.width <= title.width, "\(counted[0].size.width) against \(title.width)")
    }

    /// The pill grows outwards only, a circle for one digit.
    @Test func thePillsLeadingEdgeNeverMoves() {
        let pills = ["3", "12", "99+"].map(TabCountBadge.pill(for:))
        #expect(pills[0].width == pills[0].height)
        #expect(pills.allSatisfy { $0.minX == pills[0].minX && $0.minY == pills[0].minY && $0.height == pills[0].height })
        #expect(pills[0].width < pills[1].width && pills[1].width < pills[2].width)
    }

    /// Under the pill and round it the glyph is taken out, the same for every
    /// count; everywhere else it is the plain one.
    @Test(arguments: [false, true])
    func theCutIsTheSameForEveryCount(_ selected: Bool) throws {
        let face = try plain(selected: selected)
        let images = Self.counts.map { TabCountBadge.face(face, count: $0, traits: traits) }
        // Past the pill's first round end, a wider pill covers more.
        let round = TabCountBadge.pill(for: "3")
        var cut = 0
        for y in stride(from: CGFloat(0.5), to: face.size.height, by: 1) {
            for x in stride(from: CGFloat(0.5), to: round.midX, by: 1) {
                let first = alpha(images[0], x, y)
                #expect(images.allSatisfy { abs(alpha($0, x, y) - first) < 0.02 }, "the cut changes at \(x), \(y)")
                let reach = hypot(x - round.midX, y - round.midY)
                if reach > round.height / 2 + TabCountBadge.gap + 1 {
                    #expect(abs(first - TabAvatarBadge.alpha(of: face, at: CGPoint(x: x, y: y))) < 0.02, "the glyph changes at \(x), \(y)")
                } else if reach > round.height / 2, TabAvatarBadge.alpha(of: face, at: CGPoint(x: x, y: y)) > 0.9, first < 0.1 {
                    cut += 1
                }
            }
        }
        #expect(cut > 0, "nothing is cut out of the glyph")
    }

    /// The speech bubble's smile stays whole under the widest count.
    @Test func theSmileIsWhole() throws {
        let face = try plain(selected: false)
        let counted = TabCountBadge.face(face, count: 150, traits: traits)
        // The ink inside the ring, alone in the bubble's middle.
        let middle = CGRect(origin: .zero, size: face.size).insetBy(dx: face.size.width * 0.25, dy: face.size.height * 0.3)
        var ink = 0
        for y in stride(from: middle.minY, to: middle.maxY, by: 0.5) {
            for x in stride(from: middle.minX, to: middle.maxX, by: 0.5) {
                let before = TabAvatarBadge.alpha(of: face, at: CGPoint(x: x, y: y))
                guard before > 0.5 else { continue }
                ink += 1
                #expect(alpha(counted, x, y) > 0.4, "the smile is cut at \(x), \(y)")
            }
        }
        #expect(ink > 0, "the probe misses the smile")
    }
}
