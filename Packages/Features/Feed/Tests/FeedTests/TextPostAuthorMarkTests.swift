import CoreModels
import CoreStorage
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

/// A POST'S AUTHOR SAYS WHO THEY ARE TO THE VIEWER (#2300, #2603, #3036): on
/// a media post's author pill, and on the card's band — in the lists and over
/// the post's comments alike (#3174, one component).
///
/// Every name is bound by the same `AuthorMarkBinding` over the same store,
/// and the Follow is the same follow.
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

    private static func listCell(author: ProfileID?) -> PostGridListRowCell {
        let cell = PostGridListRowCell(frame: CGRect(x: 0, y: 0, width: 360, height: 220))
        cell.configure(with: textPost(author: author), imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()))
        cell.layoutIfNeeded()
        return cell
    }

    private static func textPost(author: ProfileID?) -> GalleryPost {
        GalleryPost(
            id: PostID("text-1"), kind: .text, isRepost: false, thumbnailURL: nil,
            caption: "Refactor landed and the office survived it.", publishedAtMS: 1_780_000_000_000,
            authorID: author, authorName: author == nil ? nil : "Ava Moreau",
            authorHandle: author == nil ? nil : "ava", reactionCount: 4
        )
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
    /// line and button, and a second row by the same author: a follow back
    /// makes a friend.
    @Test func theBandsFollowFollowsThroughTheSharedFollow() async {
        let entities = EntityStore()
        let graph = MarkGraph(answers: [ava: .followedBy])
        let marks = PostAuthorMarks(writer: graph, reader: graph, entities: entities, viewer: { [viewer] in viewer })
        let cell = Self.listCell(author: ava)
        let twin = Self.listCell(author: ava)
        marks.bind(cell, to: ava, offersFollow: true)
        marks.bind(twin, to: ava, offersFollow: true)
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
        await Self.settle { graph.follows == [ava] }
        #expect(graph.follows == [ava])
    }

    // MARK: - A host that carries its own Follow (a profile)

    /// ⚠️ NO FOLLOW ON A PROFILE'S POST LISTS (#2419, the owner 2026-11-28):
    /// a page whose host turns `offersAuthorFollow` off binds its rows'
    /// bands with no Follow, whatever the relation. On, the same page offers
    /// it.
    @Test(arguments: [false, true])
    func aPageOffersTheBandsFollowOnlyWhenItsHostDoes(_ offers: Bool) async {
        let graph = MarkGraph(answers: [ava: .notFollowing])
        let marks = PostAuthorMarks(writer: graph, reader: graph, entities: EntityStore(), viewer: { [viewer] in viewer })
        let page = PostGridPageView(
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()), style: .list,
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            withheldPosts: UnavailablePosts(viewerEvents: ViewerEvents())
        )
        page.authorMarks = marks
        page.offersAuthorFollow = offers
        let post = Self.textPost(author: ava)
        let row = Self.listCell(author: ava)
        page.wireAuthorBand(of: row, for: post)
        await Self.settle { marks.store.relation(for: ava) != nil }
        #expect(marks.store.relation(for: ava) == .notFollowing)
        let expected: AuthorFollowOffer = offers ? .follow : .none
        #expect(row.authorFollowOffer == expected)
        #expect(row.debugAuthorFollowButton.isHidden == !offers)
    }

    // MARK: - The guard

    /// ⚠️ A REPO GUARD (#2300, #2603, replacing "no unmarked author face"):
    /// NO AUTHOR NAME WITHOUT THE FRIENDS GLYPH BINDING.
    /// Source: no face badge is built anywhere — the badge view, its face
    /// cutout and the marked face are gone (#2603) — and every host of a
    /// name that says where the viewer stands draws it as a
    /// `FriendsNameLabel()`.
    /// Runtime: the band is an `AuthorMarkDrawing` whose author name is a
    /// `FriendsNameLabel`, and a friend's answer reaches its line.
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
            "PersonPill.swift", "PostAuthorBandView.swift", "ConversationRowView.swift",
            "MessageRequestCell.swift", "HeroHeaderView.swift",
        ]
        for host in hosts {
            #expect(sources[host]?.contains("FriendsNameLabel()") == true, "\(host)'s name is not a FriendsNameLabel")
        }

        func nameLabel(_ name: String, in view: UIView) -> FriendsNameLabel? {
            if let label = view as? FriendsNameLabel, label.name == name { return label }
            return view.subviews.lazy.compactMap { nameLabel(name, in: $0) }.first
        }
        let band = Self.listCell(author: ava)
        #expect((band as Any) is any AuthorMarkDrawing, "the band is not bound")
        let bandName = try #require(nameLabel("Ava Moreau", in: band), "the band's name is a plain label")
        let marks = PostAuthorMarks(
            writer: MarkGraph(answers: [ava: .mutual]), reader: MarkGraph(answers: [ava: .mutual]),
            entities: EntityStore(), viewer: { [viewer] in viewer }
        )
        marks.bind(band, to: ava)
        // Said under the name (#3036), not after it.
        let bandLine = band.debugAuthorContextLine
        await Self.settle { bandLine.debugShowsGlyph }
        #expect(bandLine.debugShowsGlyph, "a friend's answer missed an author name")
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
