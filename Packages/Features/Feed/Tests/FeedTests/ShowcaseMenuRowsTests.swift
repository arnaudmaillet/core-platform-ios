import CoreModels
import PostGrid
import Testing
import UIKit
@testable import Feed
@testable import PostSurfaces

/// A channel showcase's menu (#3116, reversing #2216's no-comments rule): a
/// showcase takes comments and reactions as any text post does, so its menu
/// offers the same rows — Comment, Like, Share and the rest.
@MainActor
struct ShowcaseMenuRowsTests {
    private func post(embed: PostEmbed?) -> GalleryPost {
        var post = GalleryPost(
            id: PostID("p-showcase"), kind: .text, isRepost: false, thumbnailURL: nil,
            caption: "Boats in at six", publishedAtMS: 1_800_000_000_000,
            authorID: ProfileID("a1"), authorName: "Ava Moreau", authorHandle: "ava", reactionCount: 12
        )
        post.embed = embed
        return post
    }

    private let harbour = PostEmbed.channel(ChannelEmbed(conversationID: ConversationID("ch-harbour"), name: "Harbour notes"))

    /// The rows' titles, in order (`PostCardMenuAction.title`).
    private func titles(_ rows: [PostCardMenuAction]) -> [String] { rows.map(\.title) }

    @Test func aShowcaseOffersCommentAndShareAsATextPostDoes() {
        let menu = PostMenuRows(comment: {})
        let showcase = titles(menu.rows(for: post(embed: harbour), anchor: UIView()))
        #expect(showcase.contains("Comment"), "a showcase's menu offered no Comment")
        #expect(showcase.contains("Share"), "a showcase's menu offered no Share")
        #expect(showcase == titles(menu.rows(for: post(embed: nil), anchor: UIView())),
                "a showcase's menu differs from a text post's: \(showcase)")
    }
}
