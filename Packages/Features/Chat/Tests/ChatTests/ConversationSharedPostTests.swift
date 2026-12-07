import CoreModels
import CoreNavigation
import CoreStorage
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import Chat
@testable import ShareSheet
@testable import ThreadKit

/// A post shared in a conversation (#2720): the media post at a photo's
/// width and its shape, the text card, the grey tile of one that is gone;
/// the chip opens the author, a tap the post; the menu, Forward and Copy
/// Link; the reply's quote; what VoiceOver reads.
@MainActor
struct ConversationSharedPostTests {
    private final class Sharing: PostSharing, @unchecked Sendable {
        var sends: [(post: SharedPost, note: String?, targets: [ShareTarget])] = []
        func shareTargets(limit: Int) async -> [ShareTarget] { [] }
        func searchTargets(query: String, limit: Int) async -> [ShareTarget] { [] }
        func send(_ post: SharedPost, note: String?, to targets: [ShareTarget]) async -> [ShareTarget] {
            sends.append((post, note, targets))
            return []
        }
    }

    private final class PostDriver: ConversationThreadDriving {
        var onPhaseChange: ((ConversationThreadPhase) -> Void)?
        var onPeerChange: ((ConversationThreadPerson) -> Void)?
        var onViewerChange: ((ConversationThreadPerson) -> Void)?
        var onReplyStateChange: ((ConversationThreadReplyDraft?) -> Void)?
        var onActionNotice: ((String, String) -> Void)?
        var onPinnedChange: ((Bool?) -> Void)?
        var onLoadingOlderChange: ((Bool) -> Void)?
        let sendsMedia = false
        let messages: [ConversationThreadMessage]
        let postSharing: (any PostSharing)?
        private(set) var openedPosts: [String] = []
        private(set) var openedAuthors: [ProfileID] = []

        init(messages: [ConversationThreadMessage], sharing: (any PostSharing)?) {
            self.messages = messages
            postSharing = sharing
        }

        func viewDidLoad() {
            onPeerChange?(ConversationThreadPerson(id: ProfileID("them"), name: "Ava", avatarURL: nil))
            onPhaseChange?(.content(messages))
        }
        func refresh() {}
        func send(_ text: String) {}
        func beginReply(to messageID: String) {}
        func cancelReply() {}
        func forward(_ messageID: String) {}
        func delete(_ messageID: String) {}
        func didTapIdentity() {}
        func togglePinned() {}
        func pickMedia(_ source: ConversationThreadMediaSource, from presenter: UIViewController) {}
        func retry(_ messageID: String) {}
        func openPost(_ postID: String) { openedPosts.append(postID) }
        func openAuthor(_ author: SharedPostPreview.Author) { openedAuthors.append(author.profileID) }
    }

    private static let wes = SharedPostPreview.Author(
        profileID: ProfileID("prof-wes"), handle: "wes", displayName: "Wes Bramley",
        avatarURL: nil, isFriend: true
    )

    private static func media(
        _ kind: SharedPostPreview.Media.Kind, width: Int = 1080, height: Int = 1350,
        duration: TimeInterval? = nil, pages: Int = 1
    ) -> SharedPost {
        .available(SharedPostPreview(postID: "post-\(kind.rawValue)", author: wes, content: .media(.init(
            kind: kind, coverURL: URL(string: "mock://cover/\(kind.rawValue)"), pixelWidth: width,
            pixelHeight: height, duration: duration, pageCount: pages
        ))))
    }

    private static let text = SharedPost.available(SharedPostPreview(
        postID: "post-text", author: wes,
        content: .text(.init(excerpt: "Weekend build log: rebuilt the pipeline", hasVoice: true, voiceDuration: 42)),
        publishedAt: Date(timeIntervalSince1970: 1_780_000_000)
    ))

    private static func message(_ id: String, post: SharedPost?, mine: Bool = false) -> ConversationThreadMessage {
        ConversationThreadMessage(
            id: id, senderID: ProfileID(mine ? "me" : "them"), body: "", sentAt: Date(),
            isMine: mine, quote: nil, sharedPost: post
        )
    }

    private func screen(_ messages: [ConversationThreadMessage], sharing: (any PostSharing)? = Sharing())
        -> (ConversationThreadViewController, PostDriver, UIWindow) {
        let driver = PostDriver(messages: messages, sharing: sharing)
        let screen = ConversationThreadViewController(
            driver: driver, mode: .full, prefill: "",
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            presence: SectionPresenceStore(scope: StorageScope()),
            voicePlayed: VoicePlayedStore(scope: StorageScope())
        )
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = UINavigationController(rootViewController: screen)
        window.isHidden = false
        screen.view.layoutIfNeeded()
        return (screen, driver, window)
    }

    private func cell(_ screen: UIViewController, item: Int = 0) throws -> ThreadRowCell {
        let stream = try #require(Self.firstView(UICollectionView.self, in: screen.view))
        stream.layoutIfNeeded()
        let cell = try #require(stream.cellForItem(at: IndexPath(item: item, section: 0)) as? ThreadRowCell)
        cell.layoutIfNeeded()
        return cell
    }

    private static func firstView<T: UIView>(_ type: T.Type, in view: UIView) -> T? {
        if let match = view as? T { return match }
        for subview in view.subviews {
            if let match = firstView(type, in: subview) { return match }
        }
        return nil
    }

    private func settle(_ condition: () -> Bool) async {
        for _ in 0..<200 where !condition() {
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    // MARK: - The bubble

    /// A photo's width, at its shape between 9:16 and 4:5: a tall video at
    /// 9:16, a landscape photo at 4:5.
    @Test func aMediaPostIsAPhotosWidthAtItsClampedShape() throws {
        let (screen, _, window) = screen([
            Self.message("tall", post: Self.media(.video, width: 1080, height: 1920, duration: 12)),
            Self.message("wide", post: Self.media(.photo, width: 1920, height: 1080)),
        ])
        defer { window.isHidden = true }
        let tall = try cell(screen, item: 0).postView
        #expect(tall.debugShape == "media")
        // Within half a point: CI's hosted Xcode 26 lays it out at 240.33 at 3×.
        #expect(abs(tall.debugFrameSize.width - ThreadMediaView.maxWidth) < 0.5, "as wide as a sent photo")
        #expect(abs(tall.debugFrameSize.height - ThreadMediaView.maxWidth * 16 / 9) < 1)
        #expect(tall.debugShowsVideoMark)
        let wide = try cell(screen, item: 1).postView
        #expect(abs(wide.debugFrameSize.height - ThreadMediaView.maxWidth * 5 / 4) < 1, "wider than 4:5 is 4:5")
        #expect(!wide.debugShowsVideoMark)
        #expect(try cell(screen, item: 0).mediaView.isHidden, "no photo bubble besides")
    }

    @Test func theShapesAreClamped() {
        #expect(ThreadSharedPostView.clampedRatio(width: 1080, height: 1350) == 0.8)
        #expect(ThreadSharedPostView.clampedRatio(width: 1920, height: 1080) == 0.8)
        let narrowest = ThreadSharedPostView.ratioRange.lowerBound
        #expect(ThreadSharedPostView.clampedRatio(width: 1080, height: 4000) == narrowest, "9:16 at the narrowest")
        #expect(ThreadSharedPostView.clampedRatio(width: 0, height: 0) == 0.8, "an unknown size is 4:5")
    }

    @Test func aCarouselCountsItsPagesAndTheChipMarksAFriend() throws {
        let (screen, _, window) = screen([Self.message("c", post: Self.media(.carousel, pages: 5))])
        defer { window.isHidden = true }
        let view = try cell(screen).postView
        #expect(view.debugPageMark == "1/5")
        #expect(view.debugShowsFriend)
    }

    /// The chip opens the author's profile; the rest of the bubble, the post.
    @Test func theChipOpensTheAuthorAndATapThePost() throws {
        let (screen, driver, window) = screen([Self.message("p", post: Self.media(.photo))])
        defer { window.isHidden = true }
        let view = try cell(screen).postView
        view.debugTapChip()
        #expect(driver.openedAuthors == [ProfileID("prof-wes")])
        view.debugTap()
        #expect(driver.openedPosts == ["post-photo"])
    }

    @Test func aTextPostIsACardWithItsAuthorFiveLinesAndItsVoice() throws {
        let (screen, driver, window) = screen([Self.message("t", post: Self.text, mine: true)])
        defer { window.isHidden = true }
        let view = try cell(screen).postView
        #expect(view.debugShape == "text")
        #expect(view.debugExcerptLines == 5)
        #expect(view.debugMetaLine?.hasPrefix("@wes · ") == true, "the line reads \(view.debugMetaLine ?? "nil")")
        #expect(view.debugVoiceLength == "0:42")
        view.debugTap()
        #expect(driver.openedPosts == ["post-text"])
    }

    /// A text card spans the text column (#2778): from the rows' text to the
    /// messages' trailing edge, however short its excerpt — not a photo's
    /// 240 pt.
    @Test func aTextCardSpansTheTextColumn() throws {
        let short = SharedPost.available(SharedPostPreview(
            postID: "post-short", author: Self.wes,
            content: .text(.init(excerpt: "Short.", hasVoice: false, voiceDuration: nil))
        ))
        let (screen, _, window) = screen([Self.message("t", post: Self.text), Self.message("s", post: short)])
        defer { window.isHidden = true }
        for item in 0..<2 {
            let view = try cell(screen, item: item).postView
            let frame = view.debugFrameInView
            let column = CommentRowView.avatarSize(for: view.traitCollection) + CommentRowView.avatarGap
            #expect(abs(frame.minX - column) < 0.5, "starts on the text column, at \(frame.minX)")
            #expect(abs(frame.maxX - view.bounds.width) < 0.5, "ends on the messages' trailing edge")
            #expect(frame.width > ThreadMediaView.maxWidth, "wider than a photo on a 390 pt screen")
        }
    }

    /// At the largest type size the card still starts on the text column
    /// (the avatar's width grows with it) and ends on the margin.
    @Test func aTextCardFollowsTheColumnAtTheLargestTypeSize() {
        let host = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 600))
        host.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        host.isHidden = false
        defer { host.isHidden = true }
        let view = ThreadSharedPostView()
        view.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            view.topAnchor.constraint(equalTo: host.topAnchor),
        ])
        view.configure(Self.text, pipeline: nil)
        host.layoutIfNeeded()
        let column = CommentRowView.avatarSize(for: view.traitCollection) + CommentRowView.avatarGap
        #expect(column > CommentRowView.avatarSize + CommentRowView.avatarGap, "the column moves with the type")
        #expect(abs(view.debugFrameInView.minX - column) < 0.5)
        #expect(abs(view.debugFrameInView.maxX - 390) < 0.5)
    }

    /// Gone: a grey tile saying so, nothing of the post, and no tap — at a
    /// photo's width.
    @Test func anUnavailablePostIsAGreyTileThatGoesNowhere() throws {
        let (screen, driver, window) = screen([Self.message("u", post: .unavailable(postID: "post-gone"))])
        defer { window.isHidden = true }
        let view = try cell(screen).postView
        #expect(view.debugShape == "unavailable")
        #expect(abs(view.debugFrameSize.width - ThreadMediaView.maxWidth) < 0.5)
        view.debugTap()
        #expect(driver.openedPosts.isEmpty)
        #expect(view.debugAccessibilityLabel == "Post unavailable")
    }

    // MARK: - VoiceOver

    @Test func voiceOverReadsEachKind() {
        #expect(ThreadSharedPostView.accessibilityLabel(for: Self.media(.video, duration: 12))
            == "Post by Wes Bramley, video, 12 seconds")
        #expect(ThreadSharedPostView.accessibilityLabel(for: Self.media(.photo)) == "Post by Wes Bramley, photo")
        #expect(ThreadSharedPostView.accessibilityLabel(for: Self.media(.carousel, pages: 5))
            == "Post by Wes Bramley, 5 items")
        #expect(ThreadSharedPostView.accessibilityLabel(for: Self.text)
            == "Post by Wes Bramley: Weekend build log: rebuilt the pipeline, voice, 42 seconds")
        #expect(ThreadSharedPostView.accessibilityLabel(for: .unavailable(postID: "x")) == "Post unavailable")
    }

    // MARK: - The menu

    @Test func theMenuIsReplyForwardCopyLinkAndDelete() {
        let (screen, _, window) = screen([
            Self.message("p", post: Self.media(.photo)),
            Self.message("u", post: .unavailable(postID: "post-gone")),
        ])
        defer { window.isHidden = true }
        #expect(screen.debugMenuTitles(for: "p") == ["Reply", "Forward", "Copy Link", "Delete"])
        #expect(screen.debugMenuTitles(for: "u") == ["Reply", "Delete"], "nothing to forward or link")
    }

    @Test func withoutMessagesSendThereIsNoForward() {
        let (screen, _, window) = screen([Self.message("p", post: Self.media(.photo))], sharing: nil)
        defer { window.isHidden = true }
        #expect(screen.debugMenuTitles(for: "p") == ["Reply", "Copy Link", "Delete"])
    }

    @Test func copyLinkCopiesThePostsLink() throws {
        let (screen, _, window) = screen([Self.message("p", post: Self.media(.photo))])
        defer { window.isHidden = true }
        let preview = try #require(Self.media(.photo).preview)
        var copied: [URL] = []
        let pasteboard = ConversationThreadViewController.copyToPasteboard
        ConversationThreadViewController.copyToPasteboard = { copied.append($0) }
        defer { ConversationThreadViewController.copyToPasteboard = pasteboard }
        screen.copyLink(of: preview)
        #expect(copied == [AppRoute.postLink(PostID("post-photo"))].compactMap(\.self))
    }

    /// Forward: the post's share sheet, and its Send sends that post with
    /// the note.
    @Test func forwardOpensThePostsSheetThatSendsIt() async throws {
        let sharing = Sharing()
        let (screen, _, window) = screen([Self.message("p", post: Self.media(.photo))], sharing: sharing)
        defer { window.isHidden = true }
        let preview = try #require(Self.media(.photo).preview)
        screen.forward(preview)
        let sheet = try #require(
            (screen.navigationController?.presentedViewController ?? screen.presentedViewController)
                as? ShareSheetViewController
        )
        let sends = try #require(sheet.configuration.sendsSelection, "the sheet sends in place")
        let lena = ShareTarget(id: ProfileID("p-lena"), displayName: "Lena", handle: "lena", avatarURL: nil)
        sends([lena], "Look")
        await settle { !sharing.sends.isEmpty }
        #expect(sharing.sends.first?.post.postID == "post-photo")
        #expect(sharing.sends.first?.note == "Look")
        #expect(sharing.sends.first?.targets == [lena])
    }

    // MARK: - The reply's quote

    /// A reply to a media post quotes its cover and the author's handle; to
    /// a text post, "Post" and the handle.
    @Test func aReplyQuotesTheCoverAndTheHandle() throws {
        let now = Date()
        func display(_ id: String, post: SharedPost? = nil, reply: String? = nil) -> MessageDisplayModel {
            MessageDisplayModel(
                message: ChatMessage(
                    id: id, senderID: ProfileID("them"), body: reply == nil ? "" : "Nice", createdAt: now,
                    isMine: false, replyToID: reply, sharedPost: post
                )
            )
        }
        let messages = ConversationThreadDriver.messages(from: [
            display("m", post: Self.media(.photo)), display("t", post: Self.text),
            display("r1", reply: "m"), display("r2", reply: "t"),
        ], peerName: "Ava")
        #expect(messages[2].quote?.snippet == "@wes")
        #expect(messages[2].quote?.coverURL == URL(string: "mock://cover/photo"))
        #expect(messages[3].quote?.snippet == "Post · @wes")
        #expect(messages[3].quote?.coverURL == nil)
        #expect(messages[0].sharedPost == Self.media(.photo))

        let (screen, _, window) = screen(messages)
        defer { window.isHidden = true }
        #expect(try cell(screen, item: 2).debugQuoteShowsCover)
        #expect(try !cell(screen, item: 3).debugQuoteShowsCover)
    }

    /// The bubble's clip plays over its own cover: its surface paints no
    /// opaque ground, so a gap before the first drawn frame shows the cover,
    /// never black (#2786).
    @Test func theBubblesSurfaceHasAClearGround() {
        let view = ThreadSharedPostView()
        #expect(!view.media.paintsOpaqueGround)
        #expect(!view.media.makeVideoRenderViewIfNeeded().paintsOpaqueGround)
    }
}
