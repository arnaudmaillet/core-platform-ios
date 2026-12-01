import CoreModels
import DesignSystem
import MediaCore
import MediaCoreFixtures
import MediaUI
import Testing
import UIKit
@testable import PostGrid

/// THE AUTHOR BAND'S NAME WEARS THE FRIENDS MARK (#2300, #2603): a text
/// post's author is this band in the lists — the flat rows, a shelf's text
/// card, For You's preview — and a friend's name carries the owner's two
/// people, as every author name does. The face is whole.
///
/// The band draws what its host's binding gives it (`FriendsNameLabel`);
/// its tap is the shared contract's (`PersonOpening`).
@MainActor
struct AuthorBandFriendsMarkTests {
    private static let width: CGFloat = 343

    private static func post(author: String? = "p1", handle: String = "ava") -> GalleryPost {
        GalleryPost(
            id: PostID("post-0001"),
            kind: .text,
            isRepost: false,
            thumbnailURL: nil,
            caption: "Refactor landed and the office survived it.",
            publishedAtMS: 1_780_000_000_000,
            authorID: author.map { ProfileID($0) },
            authorName: author == nil ? nil : "Ava Moreau",
            authorHandle: author == nil ? nil : handle,
            reactionCount: 12
        )
    }

    private static func band(_ post: GalleryPost = post(), showsIdentity: Bool = true) -> PostAuthorBandView {
        let band = PostAuthorBandView()
        band.frame = CGRect(x: 0, y: 0, width: width, height: PostAuthorBandView.avatarDiameter)
        band.configure(with: .init(post: post, showsIdentity: showsIdentity), imagePipeline: nil)
        band.layoutIfNeeded()
        return band
    }

    private static func row(_ post: GalleryPost = post()) -> PostGridListRowCell {
        let cell = PostGridListRowCell(frame: CGRect(x: 0, y: 0, width: width, height: 200))
        cell.configure(with: post, imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()))
        cell.layoutIfNeeded()
        return cell
    }

    // MARK: - The mark

    /// A friend's name carries the glyph, after it; the face wears nothing.
    @Test func theBandDrawsTheMarkItIsGiven() {
        let band = Self.band()
        band.setRelationMark(.friends, animated: false)
        band.layoutIfNeeded()
        #expect(band.relationMark == .friends)
        let name = band.debugNameLabel
        #expect(name.debugShowsGlyph)
        #expect(name.debugGlyphFrame.minX >= name.debugNameRect.maxX)
        #expect(!band.debugFaceIsMarked, "the face wears a mark")
        #expect(band.model?.relationMark == .friends, "a prop copying the row's model wears its mark")
        #expect(name.accessibilityLabel == "Ava Moreau, friend")
    }

    /// Anyone but a friend (the binding's `.none`: a one-way follow, a
    /// stranger, the viewer's own post): nothing after the name.
    @Test func anyoneElsesNameWearsNothing() {
        let band = Self.band()
        band.setRelationMark(.friends, animated: false)
        band.setRelationMark(.none, animated: false)
        band.layoutIfNeeded()
        #expect(band.relationMark == .none)
        #expect(!band.debugNameLabel.debugShowsGlyph)
        #expect(band.debugNameLabel.accessibilityLabel == "Ava Moreau")
    }

    /// A bare band names nobody, so it wears no mark whatever it is given.
    @Test func aBareBandWearsNoMark() {
        let band = Self.band(showsIdentity: false)
        band.setRelationMark(.friends, animated: false)
        #expect(band.relationMark == .none)
        #expect(band.model?.relationMark == PersonRelationMark.none)
    }

    /// A 60-character name at the largest text size truncates; the glyph
    /// stays whole, inside the name's room, clear of the "...".
    @Test func aLongNameTruncatesAndTheGlyphStaysWhole() throws {
        let long = String(String(repeating: "Alexandra Martin-Delacroix ", count: 3).prefix(60))
        let post = GalleryPost(
            id: PostID("post-0002"), kind: .text, isRepost: false, thumbnailURL: nil, caption: "Hi",
            publishedAtMS: 1_780_000_000_000, authorID: ProfileID("p1"), authorName: long, authorHandle: "alexandra",
            reactionCount: 1
        )
        let band = PostAuthorBandView()
        band.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        band.frame = CGRect(x: 0, y: 0, width: Self.width, height: 80)
        band.configure(with: .init(post: post, showsIdentity: true), imagePipeline: nil)
        band.setRelationMark(.friends, animated: false)
        band.layoutIfNeeded()
        let name = band.debugNameLabel
        #expect(name.debugNameIsTruncated)
        let glyph = name.debugGlyphFrame
        let image = try #require(name.debugGlyphImage)
        #expect(abs(glyph.width - image.size.width) < 0.01, "the glyph was squeezed")
        #expect(glyph.maxX <= name.bounds.maxX + 0.5, "the glyph was cut")
    }

    /// The mark fades in or out on a shown band; a reused row filled afresh
    /// draws it at once.
    @Test func theMarkFadesOnScreenAndAReusedRowDrawsAtOnce() {
        let band = Self.band()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: Self.width, height: 200))
        window.addSubview(band)
        defer { band.removeFromSuperview(); window.isHidden = true }
        band.setRelationMark(.friends, animated: true)
        #expect(band.debugNameLabel.debugIsFading)
        band.setRelationMark(.none, animated: true)
        #expect(band.debugNameLabel.debugIsFading)
        let model = PostAuthorBandView.Model(post: Self.post()).withRelationMark(.friends)
        band.configure(with: model, imagePipeline: nil)
        #expect(!band.debugNameLabel.debugIsFading, "a fresh fill faded")
        #expect(band.debugNameLabel.debugGlyphAlpha == 1)
    }

    /// A reveal's prop configured from the row's reading wears the row's mark
    /// — nothing pops in at the landing.
    @Test func thePropWearsTheRowsMark() throws {
        let cell = Self.row()
        cell.setAuthorRelationMark(.friends, animated: false)
        let model = try #require(cell.authorBandModel)
        let prop = PostAuthorBandView()
        prop.configure(with: model, imagePipeline: nil)
        #expect(prop.relationMark == .friends)
        #expect(!cell.debugAuthorFaceIsMarked)
        #expect(cell.debugAuthorNameLabel.debugShowsGlyph)
    }

    // MARK: - The tap (#2145, #2594)

    /// A person beside content: a tap the profile — the shared contract's,
    /// with nothing for a band that names nobody.
    @Test func theTapIsTheContracts() {
        let cell = Self.row()
        var events: [String] = []
        cell.onAuthorTapped = { events.append("profile") }
        cell.debugTapAuthor()
        #expect(events == ["profile"])

        let anonymous = Self.row(Self.post(author: nil))
        anonymous.onAuthorTapped = { events.append("ghost") }
        anonymous.debugTapAuthor()
        #expect(events == ["profile"])
    }

    // MARK: - Reuse

    /// A recycled row never wears the previous author's mark or Follow.
    @Test func aRecycledRowForgetsTheMark() {
        let cell = Self.row()
        cell.onAuthorFollowTapped = {}
        cell.onAuthorCancelFollowRequest = {}
        cell.setAuthorRelationMark(.friends, animated: false)
        cell.setAuthorFollowOffer(.follow, animated: false)
        cell.prepareForReuse()
        #expect(cell.authorRelationMark == .none)
        #expect(cell.authorFollowOffer == .none)
        #expect(cell.debugAuthorFollowButton.isHidden)
        #expect(cell.onAuthorFollowTapped == nil)
        #expect(cell.onAuthorCancelFollowRequest == nil)
        #expect(cell.onAuthorTapped == nil)
    }

    /// A reconfigure for the same author keeps the mark its host drew; a new
    /// author starts bare until the host binds them.
    @Test func aReconfigureKeepsTheSameAuthorsMark() {
        let cell = Self.row()
        cell.setAuthorRelationMark(.friends, animated: false)
        cell.configure(with: Self.post(), imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()))
        #expect(cell.authorRelationMark == .friends)
        cell.configure(
            with: Self.post(author: "p2", handle: "kenji"),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher())
        )
        #expect(cell.authorRelationMark == .none)
    }
}
