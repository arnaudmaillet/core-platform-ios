import CoreModels
import DesignSystem
import MediaCore
import MediaCoreFixtures
import MediaUI
import Testing
import UIKit
@testable import PostGrid

/// THE AUTHOR BAND'S LINE UNDER THE NAME (#3036, the owner 2026-12-19: "Oui,
/// même règle"): the lists' band — the flat rows, a shelf's text card, the
/// preview, the reveal's stand-in — says who the author is to the viewer
/// with #3035's mapping, the age after it, and its name wears no mark.
///
/// ```
///   (◯) Tessa Lima                               •••
///       👥 Friends · 2h
///   (◯) Noah Brandt                    (Follow)  •••
///       Follows you · 3d
///   (◯) Rita Moreno                    (Follow)  •••
///       @rita.moreno · 5h
/// ```
///
/// The band draws what its host's binding gives it; its tap is the shared
/// contract's (`PersonOpening`).
@MainActor
struct AuthorBandContextLineTests {
    private static let width: CGFloat = 343

    private static func post(author: String? = "p1", name: String = "Ava Moreau", handle: String = "ava") -> GalleryPost {
        GalleryPost(
            id: PostID("post-0001"),
            kind: .text,
            isRepost: false,
            thumbnailURL: nil,
            caption: "Refactor landed and the office survived it.",
            publishedAtMS: 1_780_000_000_000,
            authorID: author.map { ProfileID($0) },
            authorName: author == nil ? nil : name,
            authorHandle: author == nil ? nil : handle,
            reactionCount: 12
        )
    }

    private static func band(_ post: GalleryPost = post(), showsIdentity: Bool = true, age: String? = "2h") -> PostAuthorBandView {
        let band = PostAuthorBandView()
        band.frame = CGRect(x: 0, y: 0, width: width, height: PostAuthorBandView.avatarDiameter)
        band.configure(with: .init(post: post, showsIdentity: showsIdentity, age: age), imagePipeline: nil)
        band.menuActions = { [.report {}] }
        band.layoutIfNeeded()
        return band
    }

    private static func row(_ post: GalleryPost = post()) -> PostGridListRowCell {
        let cell = PostGridListRowCell(frame: CGRect(x: 0, y: 0, width: width, height: 200))
        cell.configure(with: post, imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()))
        cell.layoutIfNeeded()
        return cell
    }

    // MARK: - The line

    /// Each relation's line, from the one mapping, the age after it.
    @Test(arguments: [
        (FollowRelation?.some(.mutual), "Friends · 2h", true),
        (.followedBy, "Follows you · 2h", false),
        (.notFollowing, "@ava · 2h", false),
        (.following, "@ava · 2h", false),
        (nil, "@ava · 2h", false),
    ])
    func theBandSaysTheMappingsLine(_ relation: FollowRelation?, _ text: String, _ glyph: Bool) {
        let band = Self.band()
        band.setContextLine(AuthorContextLine(relation: relation), animated: false)
        band.layoutIfNeeded()
        #expect(band.debugContextLine.text == text)
        #expect(band.debugContextLine.debugShowsGlyph == glyph)
        #expect(band.model?.contextLine == AuthorContextLine(relation: relation), "a prop copying the row's model would lose it")
    }

    /// No friends mark after the name in the band (#3036): the line says it.
    /// The face wears nothing either (#2603).
    @Test func theNameWearsNoMark() {
        let band = Self.band()
        band.setContextLine(.friends, animated: false)
        band.layoutIfNeeded()
        #expect(!band.debugNameLabel.debugShowsGlyph, "the friends mark stayed after the name")
        #expect(!band.debugFaceIsMarked, "the face wears a mark")
    }

    /// The age is never cut: a long handle gives way first.
    @Test func aLongHandleNeverCutsTheAge() {
        let band = Self.band(Self.post(name: "Max", handle: "maximilian.alexander.von.hohenzollern.the.third"))
        band.setFollowOffer(.follow, animated: false)
        band.layoutIfNeeded()
        let line = band.debugContextLine
        #expect(line.debugWordsAreTruncated, "the handle did not give way")
        #expect(!line.debugAgeIsTruncated, "the age was cut")
        #expect(line.debugAgeText == " · 2h")
        let follow = band.debugFollowButton
        #expect(line.convert(line.bounds, to: band).maxX <= follow.convert(follow.bounds, to: band).minX, "the line runs under Follow")
    }

    /// VoiceOver reads the identity as one element: name, relation, age.
    @Test func voiceOverReadsNameRelationAndAge() {
        let band = Self.band(Self.post(name: "Noah Brandt", handle: "noah"))
        band.setContextLine(.followsYou, animated: false)
        #expect(band.debugSpokenIdentity == "Noah Brandt, follows you, 2h")
        let aged = PostAuthorBandView()
        aged.configure(with: .init(post: Self.post(name: "Noah Brandt", handle: "noah")).withContextLine(.followsYou), imagePipeline: nil)
        let spoken = aged.debugSpokenIdentity ?? ""
        #expect(spoken.hasPrefix("Noah Brandt, follows you, "), "the age is not read after the relation")
    }

    /// The band's Follow says "Follow" for a follower — the line says
    /// "Follows you" — on its tinted ground.
    @Test func theBandsFollowNeverSaysFollowBack() {
        let band = Self.band()
        band.setFollowOffer(.followBack, animated: false)
        #expect(band.debugFollowButton.content.title == "Follow")
        #expect(band.debugFollowButton.aspect == .rowAction, "the band's Follow lost its tinted look")
        #expect(band.debugFollowButton.currentGround != nil, "the band's Follow lost its tinted ground")
    }

    /// A bare band names nobody, so it says nothing of them.
    @Test func aBareBandSaysNothing() {
        let band = Self.band(showsIdentity: false)
        band.setContextLine(.friends, animated: false)
        #expect(band.contextLine == .handle)
        #expect(band.model?.contextLine == .handle)
    }

    // MARK: - Motion

    /// A relation landing late cross-fades the line on a shown band; a
    /// fresh fill draws it at once.
    @Test func aLateRelationCrossFadesAndAFreshFillDoesNot() {
        let band = Self.band()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 200))
        window.isHidden = false
        window.addSubview(band)
        defer { band.removeFromSuperview(); window.isHidden = true }
        band.layoutIfNeeded()
        band.setContextLine(.followsYou, animated: true)
        #expect(band.debugContextLine.debugIsCrossFading, "the late relation cut in")
        #expect(band.debugContextLine.text == "Follows you · 2h")
        band.configure(with: PostAuthorBandView.Model(post: Self.post(), age: "2h").withContextLine(.friends), imagePipeline: nil)
        #expect(!band.debugContextLine.debugIsCrossFading, "a fresh fill faded")
        #expect(band.debugContextLine.text == "Friends · 2h")
    }

    /// Following back: "Follows you" becomes "Friends" as "✓ Following"
    /// folds, not before.
    @Test func aFollowBackTurnsTheLineAtTheFold() {
        let band = Self.band()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 200))
        window.isHidden = false
        window.addSubview(band)
        defer { band.removeFromSuperview(); window.isHidden = true }
        let clock = ManualLoadingClock()
        band.debugFollowButton.loadClock = clock.clock
        band.setFollowOffer(.followBack, animated: false)
        band.setContextLine(.followsYou, animated: false)
        band.layoutIfNeeded()
        band.setFollowOffer(.following, animated: true)
        band.setContextLine(.friends, animated: true)
        #expect(band.debugFollowButton.isConfirming)
        #expect(band.debugContextLine.text == "Follows you · 2h", "Friends landed before the fold")
        #expect(band.model?.contextLine == .friends, "a stand-in would copy the old line")
        clock.advance(AuthorFollowButton.confirmationDuration + 0.1)
        #expect(band.debugContextLine.text == "Friends · 2h")
        #expect(band.debugContextLine.debugShowsGlyph)
    }

    // MARK: - The stand-in

    /// A reveal's prop configured from the row's reading says the row's
    /// line — nothing changes at the landing.
    @Test func thePropSaysTheRowsLine() throws {
        let cell = Self.row()
        cell.setAuthorContextLine(.followsYou, animated: false)
        let model = try #require(cell.authorBandModel)
        let prop = PostAuthorBandView()
        prop.configure(with: model, imagePipeline: nil)
        #expect(prop.contextLine == .followsYou)
        #expect(prop.debugContextLine.text == cell.debugAuthorContextLine.text)
        #expect(!cell.debugAuthorFaceIsMarked)
        #expect(!cell.debugAuthorNameLabel.debugShowsGlyph)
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

    /// A recycled row never says the previous author's line or Follow.
    @Test func aRecycledRowForgetsTheLine() {
        let cell = Self.row()
        cell.onAuthorFollowTapped = {}
        cell.onAuthorCancelFollowRequest = {}
        cell.setAuthorContextLine(.friends, animated: false)
        cell.setAuthorFollowOffer(.follow, animated: false)
        cell.prepareForReuse()
        #expect(cell.authorContextLine == .handle)
        #expect(cell.authorFollowOffer == .none)
        #expect(cell.debugAuthorFollowButton.isHidden)
        #expect(cell.onAuthorFollowTapped == nil)
        #expect(cell.onAuthorCancelFollowRequest == nil)
        #expect(cell.onAuthorTapped == nil)
    }

    /// A reconfigure for the same author keeps the line its host drew; a new
    /// author starts on the handle until the host binds them.
    @Test func aReconfigureKeepsTheSameAuthorsLine() {
        let cell = Self.row()
        cell.setAuthorContextLine(.friends, animated: false)
        cell.configure(with: Self.post(), imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()))
        #expect(cell.authorContextLine == .friends)
        cell.configure(
            with: Self.post(author: "p2", handle: "kenji"),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher())
        )
        #expect(cell.authorContextLine == .handle)
    }
}
