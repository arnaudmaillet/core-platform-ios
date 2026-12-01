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

/// The Messages inbox rows (#2049, the owner 2026-11-02): the unread count
/// under the time, and a friend's name carrying the owner's two people
/// (#2603), live; the face whole.
@MainActor
@Suite(.serialized)
struct InboxRelationMarkTests {
    private actor Graph: SocialGraphReading, SocialGraphWriting {
        var relations: [ProfileID: FollowRelation]
        var outcome: FollowOutcome?
        private(set) var reads = 0
        private(set) var follows: [ProfileID] = []

        init(_ relations: [ProfileID: FollowRelation], outcome: FollowOutcome? = .following) {
            self.relations = relations
            self.outcome = outcome
        }

        func set(_ relation: FollowRelation, for peer: ProfileID) { relations[peer] = relation }

        func followRelation(to profileID: ProfileID) async throws -> FollowRelation {
            reads += 1
            guard let relation = relations[profileID] else { throw URLError(.badServerResponse) }
            return relation
        }

        func setFollowing(_ following: Bool, for profileID: ProfileID) async throws {}

        func follow(_ profileID: ProfileID) async throws -> FollowOutcome {
            follows.append(profileID)
            guard let outcome else { throw URLError(.notConnectedToInternet) }
            return outcome
        }
    }

    private static let peer = ProfileID("peer-1")

    private func model(
        peers: [String] = ["peer-1"], unread: Int = 0, muted: Bool = false, pinned: Bool = false
    ) -> ConversationDisplayModel {
        ConversationDisplayModel(
            conversation: Conversation(
                id: ConversationID("c1"),
                title: "Ava Moreau",
                lastMessage: "hi",
                lastActivityAt: Date(timeIntervalSince1970: 0),
                otherMemberIDs: peers.map { ProfileID($0) },
                lastMessageIsMine: false,
                lastMessageID: "c1-latest",
                isUnread: unread > 0,
                unreadCount: unread
            ),
            now: Date(timeIntervalSince1970: 60),
            isPinned: pinned,
            isMuted: muted,
            isUnread: unread > 0,
            unreadCount: unread
        )
    }

    private func laidOutRow(
        _ model: ConversationDisplayModel, mark: PersonRelationMark = .none
    ) -> (ConversationRowView, String) {
        let row = ConversationRowView()
        let label = row.configure(with: model, mark: mark)
        row.frame = CGRect(x: 0, y: 0, width: 402, height: 76)
        row.setNeedsLayout()
        row.layoutIfNeeded()
        return (row, label)
    }

    // MARK: - The count under the time

    /// The pill's text: the count, "99+" past 99.
    @Test func thePillReadsTheCount() {
        #expect(UnreadCountPill.text(for: 1) == "1")
        #expect(UnreadCountPill.text(for: 12) == "12")
        #expect(UnreadCountPill.text(for: 120) == "99+")
    }

    /// The pill is the solid unread mark, as every pill and badge (#2062,
    /// the owner: never a gradient), with no ring (#2088).
    @Test func thePillIsTheSolidMark() {
        let pill = UnreadCountPill()
        #expect(pill.layer.borderWidth == 0)
        #expect(pill.backgroundColor == Palette.counter)
        #expect(!(pill.layer.sublayers ?? []).contains { $0 is CAGradientLayer })
    }

    /// The count sits under the time, at the row's trailing edge, and the
    /// face carries none.
    @Test(arguments: [1, 12, 120])
    func theCountSitsUnderTheTime(_ count: Int) throws {
        let (row, _) = laidOutRow(model(unread: count))
        let pill = try #require(row.debugUnreadPill)
        let time = row.debugTimeLabel
        #expect(!pill.isHidden)
        #expect(pill.shownText == UnreadCountPill.text(for: count))
        let pillFrame = pill.convert(pill.bounds, to: row)
        let timeFrame = time.convert(time.bounds, to: row)
        #expect(pillFrame.minY >= timeFrame.maxY, "the pill is not under the time")
        #expect(abs(pillFrame.maxX - timeFrame.maxX) < 0.5, "the pill is not at the time's trailing edge")
    }

    /// No pill at zero, nor on a read row.
    @Test func noPillAtZero() throws {
        let (row, _) = laidOutRow(model(unread: 0))
        #expect(try #require(row.debugUnreadPill).isHidden)
    }

    /// The glyphs come first, then the pill at the edge.
    @Test func mutedAndPinnedSitInboardOfThePill() throws {
        let (row, _) = laidOutRow(model(unread: 3, muted: true, pinned: true))
        let pill = try #require(row.debugUnreadPill)
        let pillFrame = pill.convert(pill.bounds, to: row)
        for glyph in row.debugGlyphs {
            #expect(glyph.convert(glyph.bounds, to: row).maxX <= pillFrame.minX, "a glyph past the pill")
        }
    }

    /// Nothing shifts: the time sits at the same height with or without the
    /// pill.
    @Test func theTimeDoesNotMoveForThePill() {
        let (read, _) = laidOutRow(model(unread: 0))
        let (unread, _) = laidOutRow(model(unread: 5))
        let readTime = read.debugTimeLabel.convert(read.debugTimeLabel.bounds, to: read)
        let unreadTime = unread.debugTimeLabel.convert(unread.debugTimeLabel.bounds, to: unread)
        #expect(abs(readTime.minY - unreadTime.minY) < 0.5)
    }

    /// VoiceOver hears the count.
    @Test func theLabelSaysTheCount() {
        #expect(laidOutRow(model(unread: 3)).1.contains("3 unread"))
        #expect(!laidOutRow(model(unread: 0)).1.contains("unread"))
    }

    // MARK: - The mark (#2603)

    /// The mapping: friends only — a one-way follow, a follower, a request,
    /// the viewer, someone blocked and a relation not known yet draw
    /// nothing.
    @Test func theMarkIsFriendsOnly() {
        let relations = InboxRelations(entities: EntityStore(), reader: Graph([:]), writer: Graph([:]))
        #expect(relations.mark(for: Self.peer) == .none, "a relation not known yet drew a mark")
        let expected: [(FollowRelation, PersonRelationMark)] = [
            (.notFollowing, .none), (.followedBy, .none), (.requested, .none), (.following, .none),
            (.mutual, .friends), (.viewer, .none), (.blocked, .none),
        ]
        for (relation, mark) in expected {
            relations.debugSet(relation, for: Self.peer)
            #expect(relations.mark(for: Self.peer) == mark, "\(relation)")
        }
    }

    /// A friend's name carries the glyph after it, and VoiceOver reads
    /// ", friend"; the face wears nothing.
    @Test func aFriendsNameCarriesTheGlyph() {
        let (row, label) = laidOutRow(model(), mark: .friends)
        #expect(row.relationMark == .friends)
        #expect(row.debugTitleLabel.debugShowsGlyph)
        #expect(!row.debugFaceIsMarked, "the face wears a mark")
        #expect(label.hasPrefix("Ava Moreau, friend, "), "\(label)")
        let (other, otherLabel) = laidOutRow(model(), mark: .none)
        #expect(!other.debugTitleLabel.debugShowsGlyph)
        #expect(otherLabel.hasPrefix("Ava Moreau, ") && !otherLabel.contains("friend"), "\(otherLabel)")
    }

    /// A long name truncates before the time; the glyph stays whole, after
    /// the name, at the largest text size.
    @Test func aLongNameTruncatesAndTheGlyphStaysWhole() throws {
        let long = String(String(repeating: "Alexandra Martin-Delacroix ", count: 3).prefix(60))
        let model = ConversationDisplayModel(
            conversation: Conversation(
                id: ConversationID("c2"), title: long, lastMessage: "hi", lastActivityAt: Date(timeIntervalSince1970: 0),
                otherMemberIDs: [Self.peer], lastMessageIsMine: false, lastMessageID: "c2-latest", isUnread: false, unreadCount: 0
            ),
            now: Date(timeIntervalSince1970: 60), isPinned: false, isMuted: false, isUnread: false, unreadCount: 0
        )
        let row = ConversationRowView()
        row.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        row.configure(with: model, mark: .friends)
        row.frame = CGRect(x: 0, y: 0, width: 402, height: 140)
        row.setNeedsLayout()
        row.layoutIfNeeded()
        let title = row.debugTitleLabel
        #expect(title.debugNameIsTruncated)
        let glyph = title.debugGlyphFrame
        let image = try #require(title.debugGlyphImage)
        #expect(abs(glyph.width - image.size.width) < 0.01 && glyph.maxX <= title.bounds.maxX + 0.5, "the glyph was cut")
        let time = row.debugTimeLabel
        #expect(title.convert(glyph, to: row).maxX <= time.convert(time.bounds, to: row).minX + 0.5, "the glyph runs under the time")
    }

    /// A group's name wears no mark.
    @Test func aGroupWearsNoMark() {
        let (row, _) = laidOutRow(model(peers: ["a", "b"]), mark: .friends)
        #expect(row.relationMark == .none)
    }

    /// A reused row never wears the previous person's mark, and holds no
    /// room for one.
    @Test func aReusedRowForgetsTheMark() {
        let (row, _) = laidOutRow(model(), mark: .friends)
        row.prepareForReuse()
        row.layoutIfNeeded()
        #expect(row.relationMark == .none)
        #expect(!row.debugTitleLabel.debugShowsGlyph)
    }

    /// A relation landing on a shown row fades the mark in; one configured
    /// afresh draws it at once.
    @Test func theMarkFadesOnAShownRow() {
        let (row, _) = laidOutRow(model())
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 200))
        window.addSubview(row)
        defer { row.removeFromSuperview(); window.isHidden = true }
        let label = row.setRelationMark(.friends, animated: true)
        #expect(row.debugTitleLabel.debugIsFading)
        #expect(label.hasPrefix("Ava Moreau, friend"), "the row's label did not follow the mark: \(label)")
        row.prepareForReuse()
        row.configure(with: model(), mark: .friends)
        #expect(!row.debugTitleLabel.debugIsFading, "a reused row faded")
    }

    /// THE MARK IS PASSIVE (#2419): the row keeps every touch — its tap
    /// opens the conversation — and VoiceOver is offered no Follow.
    @Test func theMarkIsPassive() {
        let (row, _) = laidOutRow(model(), mark: .friends)
        let title = row.debugTitleLabel
        let glyph = title.debugGlyphFrame
        let centre = title.convert(CGPoint(x: glyph.midX, y: glyph.midY), to: row)
        let hit = row.hitTest(centre, with: nil)
        #expect(!(hit is UIControl), "the mark took the touch")
        #expect(row.accessibilityCustomActions?.isEmpty ?? true)
    }

    // MARK: - The relations

    /// Someone the viewer follows one way wears no mark (#2603).
    @Test func aOneWayFollowWearsNoMark() async throws {
        let graph = Graph([Self.peer: .following])
        let relations = InboxRelations(entities: EntityStore(), reader: graph, writer: graph)
        relations.resolve([Self.peer])
        try #require(await settle { await relations.relation(for: Self.peer) == .following })
        #expect(relations.mark(for: Self.peer) == .none)
        let (row, _) = laidOutRow(model(), mark: relations.mark(for: Self.peer))
        #expect(!row.debugTitleLabel.debugShowsGlyph)
    }

    /// A viewer change wipes the store's answers, and the rows are told —
    /// every one.
    @Test func aViewerChangeDropsTheAnswers() async throws {
        let graph = Graph([Self.peer: .following])
        let entities = EntityStore()
        let relations = InboxRelations(entities: entities, reader: graph, writer: graph)
        var toldEveryone = false
        relations.observe(by: graph) { peers in if peers == nil { toldEveryone = true } }
        relations.resolve([Self.peer])
        try #require(await settle { await relations.relation(for: Self.peer) == .following })
        entities.viewerDidChange()
        #expect(relations.relation(for: Self.peer) == nil)
        try #require(await settle { toldEveryone }, "the rows were not told")
    }

    /// ONE STATE PER PERSON (#2049): the answers are the app's `EntityStore`
    /// — what the inbox read, a thread opened from it starts from; a follow
    /// made elsewhere (the follow channel moves the store) reaches the row.
    @Test func theAnswersAreTheAppsOneCopy() async throws {
        let graph = Graph([Self.peer: .followedBy])
        let entities = EntityStore()
        let relations = InboxRelations(entities: entities, reader: graph, writer: graph)
        var told: Set<ProfileID> = []
        relations.observe(by: graph) { told.formUnion($0 ?? []) }
        relations.resolve([Self.peer])
        try #require(await settle { await entities.relation(to: Self.peer) == .followedBy }, "not written to the store")
        entities.applyFollowChange(FollowChange(profileID: Self.peer, isFollowing: true))
        try #require(await settle { told.contains(Self.peer) })
        #expect(relations.mark(for: Self.peer) == .friends, "a follow back made elsewhere did not reach the row")
    }

    /// Back on screen, the inbox asks again: a follow made elsewhere shows.
    @Test func aRefreshAsksAgain() async throws {
        let graph = Graph([Self.peer: .notFollowing])
        let relations = InboxRelations(entities: EntityStore(), reader: graph, writer: graph)
        relations.resolve([Self.peer])
        try #require(await settle { await relations.relation(for: Self.peer) == .notFollowing })
        relations.resolve([Self.peer])
        try await Task.sleep(for: .milliseconds(30))
        #expect(await graph.reads == 1, "a known answer was asked again")
        await graph.set(.following, for: Self.peer)
        relations.resolve([Self.peer], refresh: true)
        try #require(await settle { await relations.relation(for: Self.peer) == .following })
    }
}
