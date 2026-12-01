import DesignSystem
import MediaCore
import MediaUI
import Testing
import UIKit
@testable import HeroPage

/// THE PROFILE'S NAME WEARS THE FRIENDS MARK (#2603): the owner's two
/// people after a friend's name (title2, one line, #2334), the disc whole
/// whatever the relation.
@MainActor
struct HeroHeaderRelationMarkTests {
    private struct SilentFetcher: ImageFetching {
        func fetchImageData(for url: URL) async throws -> Data { Data() }
    }

    private func makeHeader(avatar: HeroHeaderAvatar = .person) -> HeroHeaderView {
        let header = HeroHeaderView(
            imagePipeline: ImagePipeline(fetcher: SilentFetcher()),
            counters: ["Followers", "Following", "Likes"], avatar: avatar
        )
        header.chromeTopInset = 103
        header.configure(with: HeroHeaderContent(
            title: "Ada Lovelace", subtitle: "@ada", counterValues: ["1", "2", "3"]
        ))
        layOut(header)
        return header
    }

    private func layOut(_ header: HeroHeaderView) {
        header.frame = CGRect(x: 0, y: 0, width: 393, height: 1)
        header.frame.size.height = header.systemLayoutSizeFitting(
            CGSize(width: 393, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
        ).height
        header.setNeedsLayout()
        header.layoutIfNeeded()
    }

    /// A friend's name carries the glyph after it; the disc wears no badge,
    /// no cutout and no edge (#2082).
    @Test func aFriendsNameCarriesTheGlyphAndTheDiscIsWhole() {
        let header = makeHeader()
        header.setRelationMark(.friends, animated: false)
        layOut(header)
        let name = header.debugNameLabel
        #expect(name.debugShowsGlyph)
        #expect(name.debugGlyphFrame.minX >= name.debugNameRect.maxX)
        #expect(!header.debugAvatarIsMasked, "something cut out of the disc")
        #expect(header.debugAvatarRingWidth == 0)
        #expect(name.accessibilityLabel == "Ada Lovelace, friend")
    }

    /// None: nothing after the name, and nothing on the disc.
    @Test func noRelationDrawsNothing() {
        let header = makeHeader()
        header.setRelationMark(.friends, animated: false)
        header.setRelationMark(.none, animated: false)
        layOut(header)
        #expect(!header.debugNameLabel.debugShowsGlyph)
        #expect(!header.debugAvatarIsMasked)
        #expect(header.debugNameLabel.accessibilityLabel == "Ada Lovelace")
    }

    /// ⚠️ NO LAYOUT MOVE: the relation arriving moves nothing in the header
    /// — the disc, the name's line, the counters.
    @Test func theRelationArrivingMovesNothing() {
        let header = makeHeader()
        let before = (header.debugAvatarFrame, header.debugNameHalfFrame, header.debugStatFrames, header.bounds.height)
        header.setRelationMark(.friends, animated: false)
        layOut(header)
        #expect(header.debugAvatarFrame == before.0)
        #expect(header.debugNameHalfFrame == before.1)
        #expect(header.debugStatFrames == before.2)
        #expect(header.bounds.height == before.3)
    }

    /// Under the bones the name wears nothing and holds no room; the reveal
    /// brings the asked mark in with the name.
    @Test func theSkeletonWearsNoMark() {
        let header = makeHeader()
        header.setRedacted(true)
        header.setRelationMark(.friends, animated: false)
        layOut(header)
        #expect(header.shownRelationMark == .none)
        #expect(header.relationMark == .friends)
        header.setRedacted(false)
        layOut(header)
        #expect(header.shownRelationMark == .friends)
        #expect(!header.debugNameLabel.debugIsFading, "the mark faded over the name's own reveal")
    }

    /// A relation landing on a shown header fades the mark in, and a friend
    /// who stops being one fades it out.
    @Test func aChangeOnAShownHeaderFades() {
        let header = makeHeader()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 393, height: 600))
        window.addSubview(header)
        defer { header.removeFromSuperview(); window.isHidden = true }
        header.setRelationMark(.friends, animated: true)
        #expect(header.debugNameLabel.debugIsFading)
        header.setRelationMark(.none, animated: true)
        #expect(header.debugNameLabel.debugIsFading)
    }

    /// A 60-character name at the largest text size wraps on two lines
    /// (#482) and ends in "…"; the glyph stays whole after it.
    @Test func aLongNameTruncatesAndTheGlyphStaysWhole() throws {
        let header = makeHeader()
        header.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        header.configure(with: HeroHeaderContent(
            title: String(String(repeating: "Alexandra Martin-Delacroix ", count: 3).prefix(60)),
            subtitle: "@alexandra", counterValues: ["1", "2", "3"]
        ))
        header.setRelationMark(.friends, animated: false)
        layOut(header)
        let name = header.debugNameLabel
        let glyph = name.debugGlyphFrame
        let image = try #require(name.debugGlyphImage)
        #expect(abs(glyph.width - image.size.width) < 0.01, "the glyph was squeezed")
        #expect(glyph.maxX <= name.bounds.maxX + 0.5 && glyph.maxY <= name.bounds.maxY + 1, "the glyph was cut: \(glyph) in \(name.bounds)")
    }

    /// A place's or a group's header names no person: no mark.
    @Test func aCustomDiscWearsNone() {
        let header = makeHeader(avatar: .custom(UIView()))
        header.setRelationMark(.friends, animated: false)
        layOut(header)
        #expect(!header.debugNameLabel.debugShowsGlyph)
        #expect(header.debugAvatarRingWidth == 0)
    }
}
