import CoreModels
import DesignSystem
import EntityStore
import Foundation
import MediaCore
import MediaCoreFixtures
import MediaUI
import PostGrid
import Testing
import UIKit
@testable import Feed
@testable import ThreadKit
@testable import PostSurfaces

/// A TEXT POST'S AUTHOR WEARS THE FRIENDS MARK (#2300, #2603): one mark, the
/// same after every author name. A media post's author pill wears it; so do
/// a text post's author — its page's caption row — and its card's band in
/// the lists.
///
/// Both names are `FriendsNameLabel`s, bound by the same `AuthorMarkBinding`
/// over the same store as the bar's pill; the Follow is the same follow; the
/// face's tap is the shared contract's (`PersonOpening`).
@MainActor
struct TextPostAuthorMarkTests {
    private let ava = ProfileID("ava")
    private let viewer = ProfileID("me")

    /// Lets the store's lookups land — bounded, and never on the clock.
    private static func settle(until condition: () -> Bool) async {
        for _ in 0..<10_000 where !condition() {
            await Task.yield()
        }
    }

    private static func captionCell() -> CaptionBubbleCell {
        let cell = CaptionBubbleCell(frame: CGRect(x: 0, y: 0, width: 360, height: 200))
        cell.configureSeed(
            caption: "Shipping the new build tonight.", timestamp: "2h", authorName: "Ava Moreau",
            monogram: "AM", avatarURL: nil, likeCount: 3, imagePipeline: nil
        )
        cell.layoutIfNeeded()
        return cell
    }

    private static func listCell(author: ProfileID?) -> PostGridListRowCell {
        let cell = PostGridListRowCell(frame: CGRect(x: 0, y: 0, width: 360, height: 220))
        cell.configure(
            with: GalleryPost(
                id: PostID("text-1"), kind: .text, isRepost: false, thumbnailURL: nil,
                caption: "Refactor landed and the office survived it.", publishedAtMS: 1_780_000_000_000,
                authorID: author, authorName: author == nil ? nil : "Ava Moreau",
                authorHandle: author == nil ? nil : "ava", reactionCount: 4
            ),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher())
        )
        cell.layoutIfNeeded()
        return cell
    }

    private func binding(_ graph: MarkGraph, entities: EntityStore = EntityStore()) -> AuthorMarkBinding {
        let store = SnapAuthorFollowStore(writer: graph, reader: graph, entities: entities, viewer: { [viewer] in viewer })
        let binding = AuthorMarkBinding(store: store)
        store.onRelationChange = { binding.relationDidChange(for: $0) }
        store.onEveryRelationChange = { binding.viewerDidChange() }
        return binding
    }

    // MARK: - The text page's caption row

    /// The caption row is one more name of the screen's binding: the mark
    /// known at bind, the answer drawn when it lands — on a page configured
    /// ahead of time, in no window, included.
    @Test func theCaptionRowDrawsTheBindingsMark() async {
        let graph = MarkGraph(answers: [ava: .mutual])
        let binding = binding(graph)
        let cell = Self.captionCell()
        binding.bind(cell, to: ava)
        #expect(cell.authorMark == .none, "an unknown relation drew a mark")
        await Self.settle { cell.authorMark == .friends }
        #expect(cell.authorMark == .friends, "the answer missed a prefetched page's caption row")
        #expect(cell.window == nil)
        #expect(cell.debugHeaderLabel.debugShowsGlyph)
        #expect(cell.debugHeaderLabel.name == "Ava Moreau", "the mark is not on the name")
        #expect(cell.debugHeaderLabel.accessibilityLabel == "Ava Moreau, friend · 2h")
        #expect(!cell.debugAuthorFaceIsMarked, "the face wears a mark")
    }

    /// The caption's name truncates before its time and its mark: a
    /// 60-character name at the largest text size, the glyph whole.
    @Test func aLongCaptionNameTruncatesAndTheGlyphStaysWhole() throws {
        let cell = CaptionBubbleCell(frame: CGRect(x: 0, y: 0, width: 360, height: 300))
        cell.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        cell.configureSeed(
            caption: "Shipping.", timestamp: "2h",
            authorName: String(String(repeating: "Alexandra Martin-Delacroix ", count: 3).prefix(60)),
            monogram: "AM", avatarURL: nil, likeCount: 3, imagePipeline: nil
        )
        cell.setAuthorMark(.friends, animated: false)
        cell.layoutIfNeeded()
        let name = cell.debugHeaderLabel
        #expect(name.debugNameIsTruncated)
        let glyph = name.debugGlyphFrame
        let image = try #require(name.debugGlyphImage)
        #expect(abs(glyph.width - image.size.width) < 0.01 && glyph.maxX <= name.bounds.maxX + 0.5, "the glyph was cut")
    }

    /// A viewer change redraws the caption row and asks again.
    @Test func aViewerChangeRedrawsTheCaptionRow() async {
        let entities = EntityStore()
        let graph = MarkGraph(answers: [ava: .mutual])
        let binding = binding(graph, entities: entities)
        let cell = Self.captionCell()
        binding.bind(cell, to: ava)
        await Self.settle { cell.authorMark == .friends }
        #expect(cell.authorMark == .friends)
        graph.answers[ava] = .following
        entities.viewerDidChange()
        await Self.settle { graph.lookups.count == 2 }
        #expect(cell.authorMark == .none, "the new viewer's answer missed the caption row")
    }

    /// Unbound — a media page's comments sheet, a pushed post — the caption
    /// row draws no mark: a media post's author pill wears it.
    @Test func anUnboundCaptionRowDrawsNone() {
        let cell = Self.captionCell()
        #expect(cell.authorMark == .none)
        #expect(!cell.debugHeaderLabel.debugShowsGlyph)
    }

    /// The viewer's own post: nothing.
    @Test func theViewersOwnCaptionRowDrawsNone() {
        let binding = binding(MarkGraph(answers: [:]))
        let cell = Self.captionCell()
        binding.bind(cell, to: viewer)
        #expect(cell.authorMark == .none)
    }

    /// The face's tap is the host's: a person beside content, whose tap
    /// pushes the profile (#2594); no hold. The mark is passive (#2419).
    @Test func theCaptionFacesTapOpensTheProfile() throws {
        let cell = Self.captionCell()
        var events: [String] = []
        cell.onAvatarTap = { events.append("profile") }
        cell.setAuthorMark(.friends, animated: false)
        cell.debugTapAuthor()
        #expect(events == ["profile"])
        #expect(cell.debugHeaderLabel.subviews.allSatisfy { !$0.isUserInteractionEnabled })
        // A recycled row forgets the author's mark and the route.
        cell.prepareForReuse()
        #expect(cell.authorMark == .none)
        #expect(cell.onAvatarTap == nil)
    }

    /// The other rows of the stream stay bare: the mark is the post's
    /// author's, as on a media post.
    @Test func aCommentsRowWearsNoMark() {
        let row = CommentRowView()
        row.setAuthorMark(.friends, animated: false)
        #expect(row.authorMark == .none)
        #expect(!row.debugHeaderLabel.debugShowsGlyph)
        #expect(row.debugCaptionOpening == nil)
    }

    // MARK: - The lists' author band

    /// A list card's band, bound through the lists' binding: the line under
    /// the name drawn as known, the answer landing on a card in no window
    /// (#3036: "Friends" under the name, no mark after it).
    @Test func theListsBandDrawsTheBindingsMark() async {
        let graph = MarkGraph(answers: [ava: .mutual])
        let marks = PostAuthorMarks(writer: graph, reader: graph, entities: EntityStore(), viewer: { [viewer] in viewer })
        let cell = Self.listCell(author: ava)
        marks.bind(cell, to: ava)
        await Self.settle { cell.authorContextLine == .friends }
        #expect(cell.authorContextLine == .friends)
        #expect(cell.debugAuthorContextLine.debugShowsGlyph)
        #expect(!cell.debugAuthorNameLabel.debugShowsGlyph, "the band's name kept its mark")
    }

    /// The viewer's own post says the handle on its band.
    @Test func theViewersOwnBandWearsNothing() {
        let graph = MarkGraph(answers: [:])
        let marks = PostAuthorMarks(writer: graph, reader: graph, entities: EntityStore(), viewer: { [viewer] in viewer })
        let cell = Self.listCell(author: viewer)
        marks.bind(cell, to: viewer)
        #expect(cell.authorContextLine == .handle)
    }

    /// The band's Follow (#2419) follows through the shared follow: the
    /// optimistic flip lands on every name bound to the author — the band's
    /// mark and button, a second row by the same author, and a text page's
    /// caption row on the same store: a follow back makes a friend.
    @Test func theBandsFollowFollowsThroughTheSharedFollow() async {
        let entities = EntityStore()
        let graph = MarkGraph(answers: [ava: .followedBy])
        let marks = PostAuthorMarks(writer: graph, reader: graph, entities: entities, viewer: { [viewer] in viewer })
        let cell = Self.listCell(author: ava)
        let twin = Self.listCell(author: ava)
        let caption = Self.captionCell()
        marks.bind(cell, to: ava, offersFollow: true)
        marks.bind(twin, to: ava, offersFollow: true)
        marks.bind(caption, to: ava)
        await Self.settle { cell.authorFollowOffer == .followBack }
        #expect(cell.authorFollowOffer == .followBack)
        #expect(cell.authorContextLine == .followsYou, "a follower's band does not say Follows you")
        #expect(cell.debugAuthorFollowButton.content.title == "Follow", "the band's Follow says Follow back")
        #expect(!cell.debugAuthorFollowButton.isHidden)

        cell.onAuthorFollowTapped = { [ava] in
            marks.follow(ava, handle: "ava", name: "Ava Moreau", from: cell)
        }
        cell.debugAuthorFollowButton.debugTap()
        #expect(cell.authorContextLine == .friends, "the optimistic flip missed the band")
        #expect(cell.authorFollowOffer == .following)
        #expect(twin.authorFollowOffer == .following, "the same author's other row did not update")
        #expect(twin.authorContextLine == .friends)
        #expect(caption.authorMark == .friends, "a follow on the band missed the caption row")
        await Self.settle { graph.follows == [ava] }
        #expect(graph.follows == [ava])
    }

    // MARK: - The guard

    /// ⚠️ A REPO GUARD (#2300, #2603, replacing "no unmarked author face"):
    /// NO AUTHOR NAME WITHOUT THE FRIENDS GLYPH BINDING.
    /// Source: no face badge is built anywhere — the badge view, its face
    /// cutout and the marked face are gone (#2603) — and every host of a
    /// name that says where the viewer stands draws it as a
    /// `FriendsNameLabel()`.
    /// Runtime: the caption row and the band are `AuthorMarkDrawing`s whose
    /// author name is a `FriendsNameLabel`, and a friend's answer reaches it.
    /// The retired face marks' initialisers, spelled in pieces so the
    /// repository's own search for them stays empty (#2603's done-when).
    private static let retiredFaceMarks = [
        ["Relation", "BadgeView("], ["Face", "Cutout("], ["RelationMarked", "AvatarView("],
    ].map { $0.joined() }

    @Test func noAuthorNameWithoutTheFriendsBinding() async throws {
        let packages = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // FeedTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // Feed
            .deletingLastPathComponent() // Features
            .deletingLastPathComponent() // Packages
        let folders = [
            "Features/Feed/Sources", "Features/Chat/Sources", "Features/Profile/Sources", "Core/PostGrid/Sources",
            "Core/ThreadKit/Sources", "Core/PostSurfaces/Sources", "Core/MediaCore/Sources", "Core/HeroPage/Sources",
        ]
        var badges: [String] = []
        var sources: [String: String] = [:]
        for folder in folders {
            let enumerator = FileManager.default.enumerator(
                at: packages.appendingPathComponent(folder), includingPropertiesForKeys: nil
            )
            while let url = enumerator?.nextObject() as? URL {
                guard url.pathExtension == "swift", let text = try? String(contentsOf: url, encoding: .utf8)
                else { continue }
                // Comments may name the old shapes; code may not.
                let code = text.split(separator: "\n", omittingEmptySubsequences: false)
                    .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
                    .joined(separator: "\n")
                sources[url.lastPathComponent] = code
                if Self.retiredFaceMarks.contains(where: code.contains) {
                    badges.append(url.lastPathComponent)
                }
            }
        }
        #expect(sources["PostAuthorBandView.swift"] != nil, "the guard reads no source")
        #expect(badges.isEmpty, "a face badge is built again: \(badges)")
        let hosts = [
            "PersonPill.swift", "PostAuthorBandView.swift", "CommentRowView.swift", "ConversationRowView.swift",
            "MessageRequestCell.swift", "HeroHeaderView.swift",
        ]
        for host in hosts {
            #expect(sources[host]?.contains("FriendsNameLabel()") == true, "\(host)'s name is not a FriendsNameLabel")
        }

        func nameLabel(_ name: String, in view: UIView) -> FriendsNameLabel? {
            if let label = view as? FriendsNameLabel, label.name == name { return label }
            return view.subviews.lazy.compactMap { nameLabel(name, in: $0) }.first
        }
        let caption = Self.captionCell()
        let band = Self.listCell(author: ava)
        #expect((caption as Any) is any AuthorMarkDrawing, "the caption row is not bound")
        #expect((band as Any) is any AuthorMarkDrawing, "the band is not bound")
        let captionName = try #require(nameLabel("Ava Moreau", in: caption), "the caption row's name is a plain label")
        let bandName = try #require(nameLabel("Ava Moreau", in: band), "the band's name is a plain label")
        let marks = PostAuthorMarks(
            writer: MarkGraph(answers: [ava: .mutual]), reader: MarkGraph(answers: [ava: .mutual]),
            entities: EntityStore(), viewer: { [viewer] in viewer }
        )
        marks.bind(caption, to: ava)
        marks.bind(band, to: ava)
        // The band says it under the name (#3036), the caption row after it.
        let bandLine = band.debugAuthorContextLine
        await Self.settle { captionName.debugShowsGlyph && bandLine.debugShowsGlyph }
        #expect(captionName.debugShowsGlyph && bandLine.debugShowsGlyph, "a friend's answer missed an author name")
        #expect(!bandName.debugShowsGlyph, "the band's name kept its mark")
    }
}

/// A follow graph that answers at once from `answers`, recording each ask
/// and each follow.
@MainActor
private final class MarkGraph: SocialGraphReading, SocialGraphWriting {
    var answers: [ProfileID: FollowRelation]
    private(set) var lookups: [ProfileID] = []
    private(set) var follows: [ProfileID] = []

    init(answers: [ProfileID: FollowRelation]) {
        self.answers = answers
    }

    func followRelation(to profileID: ProfileID) async throws -> FollowRelation {
        lookups.append(profileID)
        guard let answer = answers[profileID] else { throw URLError(.resourceUnavailable) }
        return answer
    }

    func setFollowing(_ following: Bool, for profileID: ProfileID) async throws {}

    func follow(_ profileID: ProfileID) async throws -> FollowOutcome {
        follows.append(profileID)
        return .following
    }
}
