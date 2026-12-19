import Testing
import UIKit
@testable import Feed

/// A collection's bar mirror is a strip of its pages, moved by the
/// carousel's scroll (#3012, the owner's device check: the blur changed only
/// once the page had landed). Each page's reflection stands where its page
/// stands, so the line never separates a picture from its reflection.
@MainActor
struct SnapBarMirrorStripTests {
    private static let width: CGFloat = 400

    private func mirror() -> SnapBarGround.MirrorView {
        let mirror = SnapBarGround.MirrorView(frame: CGRect(x: 0, y: 0, width: Self.width, height: 120))
        mirror.pictureAreaHeight = 700
        mirror.picture.image = Self.image(.red)
        return mirror
    }

    @Test func aSinglePictureStandsStillWhateverTheScroll() {
        let slots = SnapBarGround.PageSlots(count: 1, current: 0, stride: Self.width, position: 0.6)
        #expect(slots.offset(of: 0) == 0)
        #expect(SnapBarGround.PageSlots().offset(of: 3) == 0)
    }

    /// Half way from page 1 to page 2: page 1's reflection is half out to the
    /// left, page 2's half in from the right — as the pages over them.
    @Test func eachPageStandsWhereItsPageIs() {
        let slots = SnapBarGround.PageSlots(count: 3, current: 1, stride: Self.width, position: 1.5)
        #expect(slots.offset(of: 1) == -Self.width / 2)
        #expect(slots.offset(of: 2) == Self.width / 2)
        #expect(slots.offset(of: 0) == -Self.width * 1.5)
    }

    @Test func theStripFollowsTheScrollOnTheSameTurn() {
        let mirror = mirror()
        mirror.setPages([Self.image(.blue), Self.image(.red), Self.image(.green)], current: 1, stride: Self.width)
        #expect(mirror.neighbours.keys.sorted() == [0, 2], "the pages beside the current one have no reflection")
        mirror.setScrollPosition(1.25)
        #expect(abs(mirror.picture.center.x - (Self.width / 2 - Self.width / 4)) < 0.5)
        let next = mirror.neighbours[2]?.center.x ?? .nan
        #expect(abs(next - (Self.width / 2 + Self.width * 0.75)) < 0.5)
    }

    /// The page left keeps the very picture its mirror showed (a clip's live
    /// frame), not its cover; a new post forgets it.
    @Test func aPageLeftKeepsThePictureItShowed() {
        let mirror = mirror()
        let covers = [Self.image(.blue), Self.image(.red)]
        mirror.setPages(covers, current: 0, stride: Self.width)
        let shown = Self.image(.yellow)
        mirror.hold(shown, onPage: 0)
        mirror.setPages(covers, current: 1, stride: Self.width)
        #expect(mirror.neighbours[0]?.image === shown)
        mirror.setPages([Self.image(.cyan), Self.image(.magenta)], current: 1, stride: Self.width)
        #expect(mirror.neighbours[0]?.image !== shown, "a new post kept the last one's frame")
    }

    /// A page beside the current one keeps the bar's mirror on while the
    /// current page has nothing to reflect yet (a clip before its first
    /// frame): its own slot stays dark, the bar never turns all black.
    @Test func aNeighbourKeepsTheMirrorOnWhileTheCurrentPageHasNoPicture() {
        let mirror = mirror()
        mirror.picture.image = nil
        #expect(!mirror.hasPicture)
        mirror.setPages([Self.image(.blue), nil], current: 1, stride: Self.width)
        #expect(mirror.hasPicture)
    }

    @Test func aSinglePictureHasNoNeighbours() {
        let mirror = mirror()
        mirror.setPages([Self.image(.blue), Self.image(.red)], current: 0, stride: Self.width)
        mirror.setPages([], current: 0, stride: 0)
        #expect(mirror.neighbours.isEmpty)
        mirror.setScrollPosition(0.5)
        #expect(abs(mirror.picture.center.x - Self.width / 2) < 0.5)
    }

    private static func image(_ colour: UIColor) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 40, height: 70), format: format).image { context in
            colour.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 70))
        }
    }
}
