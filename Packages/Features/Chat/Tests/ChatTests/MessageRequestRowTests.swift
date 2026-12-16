import CoreModels
import DesignSystem
import EntityStore
import Foundation
import MediaCore
import MediaUI
import TestSupport
import Testing
import UIKit
@testable import Chat

/// The request row, reworked (#2088, the owner 2026-11-03): a friend's name
/// carries the owner's two people as an All row's does (#2603), the ✕ is a
/// bare glyph; Accept and the ✕ sit on the row's midline, with no count
/// (#2171).
@MainActor
@Suite(.serialized)
struct MessageRequestRowTests {
    private actor Graph: SocialGraphReading, SocialGraphWriting {
        let relation: FollowRelation
        private(set) var follows: [ProfileID] = []
        init(_ relation: FollowRelation) { self.relation = relation }
        func followRelation(to profileID: ProfileID) async throws -> FollowRelation { relation }
        func setFollowing(_ following: Bool, for profileID: ProfileID) async throws {}
        func follow(_ profileID: ProfileID) async throws -> FollowOutcome {
            follows.append(profileID)
            return .following
        }
    }

    /// One request in each request folder.
    private actor OneRequestPerFolder: ChatProviding {
        func loadInbox(_ folder: InboxFolder, after pageToken: String?) async throws -> InboxPage {
            let rows = folder == .requests || folder == .hiddenRequests ? [conversation(folder == .requests ? "r1" : "h1")] : []
            return InboxPage(conversations: rows, nextPageToken: nil)
        }

        private func conversation(_ id: String) -> Conversation {
            Conversation(
                id: ConversationID(id), title: "Name \(id)", lastMessage: "hi",
                lastActivityAt: Date(timeIntervalSince1970: 0),
                otherMemberIDs: [ProfileID("peer-\(id)")], lastMessageID: "\(id)-latest"
            )
        }

        func viewerProfileID() async throws -> ProfileID { ProfileID("me") }
        func loadConversations() async throws -> [Conversation] { [] }
        func loadMessages(in conversationID: ConversationID) async throws -> [ChatMessage] { [] }
        func send(_ body: String, to conversationID: ConversationID, replyingTo replyToID: String?) async throws -> ChatMessage {
            ChatMessage(id: "m", senderID: ProfileID("me"), body: body, createdAt: Date(), isMine: true)
        }
        func markRead(_ conversationID: ConversationID, upTo messageID: String) async throws {}
        func directConversation(with profileID: ProfileID) async throws -> ConversationID { ConversationID("dm") }
    }

    private func model(unread: Int = 0) -> ConversationDisplayModel {
        ConversationDisplayModel(
            conversation: Conversation(
                id: ConversationID("r1"),
                title: "Ava Moreau",
                lastMessage: "hi",
                lastActivityAt: Date(timeIntervalSince1970: 0),
                otherMemberIDs: [ProfileID("peer-1")],
                lastMessageIsMine: false,
                lastMessageID: "r1-latest",
                isUnread: unread > 0,
                unreadCount: unread
            ),
            now: Date(timeIntervalSince1970: 60),
            isUnread: unread > 0,
            unreadCount: unread
        )
    }

    private func laidOut(
        _ model: ConversationDisplayModel, mark: PersonRelationMark = .none
    ) -> MessageRequestCell {
        let cell = MessageRequestCell(style: .default, reuseIdentifier: nil)
        cell.configure(with: model, mark: mark)
        let height = cell.systemLayoutSizeFitting(
            CGSize(width: 402, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
        ).height
        cell.frame = CGRect(x: 0, y: 0, width: 402, height: height)
        cell.setNeedsLayout()
        cell.layoutIfNeeded()
        return cell
    }

    private func frame(of view: UIView, in cell: UITableViewCell) -> CGRect {
        view.convert(view.bounds, to: cell.contentView)
    }

    // MARK: - The friends mark (#2603)

    /// A friend's name carries the glyph after it, read ", friend"; anyone
    /// else's carries nothing. The face wears nothing.
    @Test func aFriendsNameCarriesTheGlyph() {
        let cell = laidOut(model(), mark: .friends)
        #expect(cell.relationMark == .friends)
        #expect(cell.debugNameLabel.debugShowsGlyph)
        #expect(cell.debugFace.layer.mask == nil, "the face wears a mark")
        #expect(cell.contentView.accessibilityLabel?.hasPrefix("Ava Moreau, friend, ") == true)
        let other = laidOut(model(), mark: .none)
        #expect(!other.debugNameLabel.debugShowsGlyph)
        #expect(other.contentView.accessibilityLabel?.contains("friend") == false)
    }

    /// A long name truncates before the time and the decision; the glyph
    /// stays whole, at the largest text size.
    @Test func aLongNameTruncatesAndTheGlyphStaysWhole() throws {
        let long = String(String(repeating: "Alexandra Martin-Delacroix ", count: 3).prefix(60))
        let model = ConversationDisplayModel(
            conversation: Conversation(
                id: ConversationID("r2"), title: long, lastMessage: "hi", lastActivityAt: Date(timeIntervalSince1970: 0),
                otherMemberIDs: [ProfileID("peer-2")], lastMessageIsMine: false, lastMessageID: "r2-latest",
                isUnread: false, unreadCount: 0
            ),
            now: Date(timeIntervalSince1970: 60), isUnread: false, unreadCount: 0
        )
        let cell = MessageRequestCell(style: .default, reuseIdentifier: nil)
        cell.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        cell.configure(with: model, mark: .friends)
        cell.frame = CGRect(x: 0, y: 0, width: 402, height: 160)
        cell.setNeedsLayout()
        cell.layoutIfNeeded()
        let name = cell.debugNameLabel
        #expect(name.debugNameIsTruncated)
        let glyph = name.debugGlyphFrame
        let image = try #require(name.debugGlyphImage)
        #expect(abs(glyph.width - image.size.width) < 0.01 && glyph.maxX <= name.bounds.maxX + 0.5, "the glyph was cut")
    }

    /// The mark fades in on a shown row; a reused row never wears the
    /// previous person's.
    @Test func theMarkFadesAndAReusedRowForgetsIt() {
        let cell = laidOut(model())
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 200))
        window.addSubview(cell)
        defer { cell.removeFromSuperview(); window.isHidden = true }
        cell.setRelationMark(.friends, animated: true)
        #expect(cell.debugNameLabel.debugIsFading)
        #expect(cell.contentView.accessibilityLabel?.hasPrefix("Ava Moreau, friend") == true)
        cell.prepareForReuse()
        #expect(cell.relationMark == .none)
        #expect(!cell.debugNameLabel.debugShowsGlyph)
    }

    // MARK: - The ✕

    /// The Suggestions row's ✕: a bare glyph, no bubble, the tertiary ink.
    @Test func theDeclineIsABareGlyph() {
        let cell = laidOut(model())
        let decline = cell.debugDismissButton
        #expect(decline.style == .glyph)
        #expect(decline.content.symbol == AppSymbol.closeMark.rawValue)
        #expect(decline.inkColor == .tertiaryLabel)
        #expect(decline.accessibilityLabel == "Decline request from Ava Moreau")
    }

    // MARK: - No count, the actions on the midline (#2171)

    /// No count view on a new request with several messages: the bold
    /// preview says it is new, VoiceOver says "New request".
    @Test func aNewRequestShowsNoCountAndSaysNewRequest() {
        let cell = laidOut(model(unread: 5))
        #expect(!Self.subviews(of: cell.contentView).contains { $0 is UnreadCountPill }, "a count view on the row")
        #expect(contentLabel(cell).contains(MessageRequestCell.newWords))
        #expect(!contentLabel(cell).contains("unread"), "VoiceOver still reads a message count")
    }

    /// A seen request says nothing of the kind.
    @Test func aSeenRequestIsNotNew() {
        let cell = laidOut(model())
        #expect(!contentLabel(cell).contains(MessageRequestCell.newWords))
    }

    /// Accept and the ✕ on the face's midline, new or seen, and the
    /// actions don't move between the two.
    @Test(arguments: [0, 5])
    func theActionsSitOnTheFacesMidline(_ unread: Int) {
        let cell = laidOut(model(unread: unread))
        let face = frame(of: cell.debugFace, in: cell)
        let accept = frame(of: cell.debugAcceptButton, in: cell)
        let decline = frame(of: cell.debugDismissButton, in: cell)
        #expect(abs(accept.midY - face.midY) <= 0.5, "Accept off the face's midline: \(accept.midY) vs \(face.midY)")
        #expect(abs(decline.midY - face.midY) <= 0.5, "the ✕ off the face's midline: \(decline.midY) vs \(face.midY)")
        #expect(abs(cell.bounds.height / 2 - face.midY) <= 0.5, "the face off the row's midline")
    }

    /// The trailing edge is unchanged: the ✕ ends at the row's margin.
    @Test func theTrailingEdgeIsUnchanged() {
        let cell = laidOut(model(unread: 2))
        let decline = frame(of: cell.debugDismissButton, in: cell)
        #expect(abs(decline.maxX - (cell.bounds.width - Spacing.lg)) < 0.5, "\(decline.maxX) in \(cell.bounds.width)")
    }

    /// At the default text size the row keeps the shared pitch: the same
    /// height as an All row, measured the same way — the two lines decide it.
    @Test func theRowKeepsTheSharedPitch() {
        let request = laidOut(model(unread: 2))
        let conversation = ConversationCell(style: .default, reuseIdentifier: nil)
        conversation.configure(with: model(unread: 2))
        let allRow = conversation.systemLayoutSizeFitting(
            CGSize(width: 402, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
        ).height
        #expect(request.bounds.height == allRow, "the row grew: \(request.bounds.height) against an All row's \(allRow)")
        #expect(MessageRequestCell.actionColumnHeight(accept: request.debugAcceptButton) <= PersonRowMetrics.textHeight([.headline, .subheadline]))
    }

    private static func subviews(of view: UIView) -> [UIView] {
        view.subviews + view.subviews.flatMap { subviews(of: $0) }
    }

    private func contentLabel(_ cell: MessageRequestCell) -> String { cell.contentView.accessibilityLabel ?? "" }

    // MARK: - The screens

    /// Both request screens get the relations: their rows' names take the
    /// relation the graph answers.
    @Test(arguments: [InboxFolder.requests, .hiddenRequests])
    func theRequestScreensWearTheMark(_ folder: InboxFolder) async throws {
        let graph = Graph(.mutual)
        let relations = InboxRelations(entities: EntityStore(), reader: graph, writer: graph)
        let catalog = InboxCatalog(repository: OneRequestPerFolder())
        let screen = MessageRequestsViewController(
            viewModel: MessageRequestsViewModel(catalog: catalog, folder: folder), relations: relations
        )
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        screen.loadViewIfNeeded()
        screen.view.frame = window.bounds
        window.addSubview(screen.view)
        defer { window.isHidden = true }
        catalog.reload()
        func firstCell() -> MessageRequestCell? {
            guard let table = screen.view.subviews.compactMap({ $0 as? UITableView }).first else { return nil }
            table.layoutIfNeeded()
            return table.visibleCells.compactMap { $0 as? MessageRequestCell }.first
        }
        try #require(await settle { firstCell() != nil }, "no request row")
        try #require(await settle { firstCell()?.relationMark == .friends }, "the name wears no mark")
    }
}
