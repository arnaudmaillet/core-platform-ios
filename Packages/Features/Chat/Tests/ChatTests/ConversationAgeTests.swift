import CoreModels
import DesignSystem
import Foundation
import Testing
@testable import Chat

/// The Messages list's age is the `age` role (#3028): a conversation a year
/// old reads its date in the region's order, never "52w", and VoiceOver
/// hears the age spoken.
struct ConversationAgeTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func model(lastActivityAt: Date?) -> ConversationDisplayModel {
        ConversationDisplayModel(
            conversation: Conversation(
                id: ConversationID("c1"),
                title: "Ava Moreau",
                lastMessage: "hi",
                lastActivityAt: lastActivityAt,
                otherMemberIDs: [ProfileID("peer-1")],
                lastMessageIsMine: false,
                lastMessageID: "c1-latest",
                isUnread: false,
                unreadCount: 0
            ),
            now: Self.now
        )
    }

    @Test func aYearOldConversationReadsItsDateNeverWeeks() {
        let then = Self.now.addingTimeInterval(-365 * 86_400)
        let row = model(lastActivityAt: then)
        #expect(row.timeText == TimeText.string(then, as: .age, now: Self.now))
        #expect(!row.timeText.hasSuffix("w"), "the 52w bug")
        #expect(row.timeText.contains { $0.isNumber } && row.timeText.count > 3, "a numeric date: \(row.timeText)")
        #expect(row.spokenTimeText.hasPrefix("on "))
        #expect(row.lastActivityAt == then)
    }

    @Test func aRecentConversationReadsItsShortAgeAndSpeaksItWhole() {
        let row = model(lastActivityAt: Self.now.addingTimeInterval(-300))
        #expect(row.timeText == "5m")
        #expect(row.spokenTimeText == "5 minutes ago")
    }

    @Test func aConversationWithNoActivityShowsNoTime() {
        let row = model(lastActivityAt: nil)
        #expect(row.timeText.isEmpty && row.spokenTimeText.isEmpty && row.lastActivityAt == nil)
    }
}
