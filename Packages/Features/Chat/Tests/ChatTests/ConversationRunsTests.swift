import CoreModels
import Foundation
import Testing
@testable import Chat
@testable import ThreadKit

/// The grouping rule of a conversation's runs (#3029), from the message list
/// alone: consecutive messages from one person, each within five minutes of
/// the one before, on one day, form a run — broken by another author, a
/// longer gap, a day pill, a reply, a system line, or a message of the
/// viewer's that did not send.
struct ConversationRunsTests {
    /// A fixed calendar and clock: the rule never reads the device's.
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        return calendar
    }()
    /// 18 December 2026, 17:00 in Paris.
    private static let five = calendar.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 17))!

    private static let sofia = ProfileID("sofia")
    private static let tom = ProfileID("tom")
    private static let me = ProfileID("me")

    private static func message(
        _ id: String, from sender: ProfileID = sofia, at seconds: TimeInterval, base: Date = five,
        quote: ConversationThreadMessage.Quote? = nil, media: ConversationThreadMedia? = nil,
        delivery: ConversationThreadDelivery = .sent, sharedPost: SharedPost? = nil, system: Bool = false
    ) -> ConversationThreadMessage {
        ConversationThreadMessage(
            id: id, senderID: sender, body: media == nil && sharedPost == nil ? "Message \(id)" : "",
            sentAt: base.addingTimeInterval(seconds), isMine: sender == me, quote: quote, media: media,
            delivery: delivery, sharedPost: sharedPost, isSystem: system
        )
    }

    private func positions(_ messages: [ConversationThreadMessage], isChannel: Bool = false) -> [ThreadRunPosition?] {
        let positions = ConversationRuns.positions(of: messages, isChannel: isChannel, calendar: Self.calendar)
        return messages.map { positions[$0.id] }
    }

    @Test func oneAuthorsMessagesFormARunWithItsFirstAndItsLast() {
        let run = [0, 60, 120, 180].enumerated().map { Self.message("s\($0.offset)", at: TimeInterval($0.element)) }
        #expect(positions(run) == [.first, .middle, .middle, .last])
        #expect(positions([Self.message("one", at: 0)]) == [.alone])
    }

    /// The hour on a run's first message stays honest: each message is
    /// within five minutes of the one before.
    @Test func fourFiftyNineApartContinuesAndFiveOhOneStartsANewRun() {
        let head = Self.message("a", at: 0)
        #expect(ConversationRuns.continues(Self.message("b", at: 4 * 60 + 59), after: head, calendar: Self.calendar))
        #expect(ConversationRuns.continues(Self.message("b", at: 5 * 60), after: head, calendar: Self.calendar))
        #expect(!ConversationRuns.continues(Self.message("b", at: 5 * 60 + 1), after: head, calendar: Self.calendar))
        // Measured from the message before, not from the run's first: a run
        // can outlast five minutes, a step in it cannot.
        let stepping = [0, 240, 480, 720].enumerated().map { Self.message("s\($0.offset)", at: TimeInterval($0.element)) }
        #expect(positions(stepping) == [.first, .middle, .middle, .last])
        #expect(positions([head, Self.message("late", at: 5 * 60 + 1)]) == [.alone, .alone])
    }

    /// A day pill stands between two messages across midnight: two minutes
    /// apart, two runs.
    @Test func midnightStartsANewRun() {
        let midnight = Self.calendar.date(from: DateComponents(year: 2026, month: 12, day: 19))!
        let late = Self.message("late", at: -60, base: midnight)
        let early = Self.message("early", at: 60, base: midnight)
        #expect(!ConversationRuns.continues(early, after: late, calendar: Self.calendar))
        #expect(positions([late, early]) == [.alone, .alone])
    }

    /// A reply's quote stands on the name line, right of the hour (#753): it
    /// needs that line, so it opens a run — which the next message may join.
    @Test func aReplyOpensARun() {
        let quote = ConversationThreadMessage.Quote(messageID: "x", author: "You", snippet: "Are you around?")
        let messages = [
            Self.message("a", at: 0), Self.message("reply", at: 30, quote: quote), Self.message("after", at: 60),
        ]
        #expect(positions(messages) == [.alone, .first, .last])
    }

    /// A photo, a clip, a voice and a shared post join a run like a text.
    @Test func mediaVoiceAndSharedPostsJoinTheRun() {
        let messages = [
            Self.message("text", at: 0),
            Self.message("photo", at: 10, media: ConversationThreadMedia(kind: .image, url: nil)),
            Self.message("clip", at: 20, media: ConversationThreadMedia(kind: .video, url: nil)),
            Self.message("voice", at: 30, media: ConversationThreadMedia(kind: .voice, url: nil, duration: 4)),
            Self.message("post", at: 40, sharedPost: .unavailable(postID: "post-gone")),
        ]
        #expect(positions(messages) == [.first, .middle, .middle, .middle, .last])
    }

    /// Deleting or unsending a run's first message: the next one becomes the
    /// head, and its neighbours are worked out again — from the list.
    @Test func deletingTheHeadPromotesTheNextMessage() {
        let messages = [
            Self.message("t1", from: Self.tom, at: -60),
            Self.message("s1", at: 0), Self.message("s2", at: 60), Self.message("s3", at: 120),
        ]
        #expect(positions(messages) == [.alone, .first, .middle, .last])
        let afterDelete = messages.filter { $0.id != "s1" }
        #expect(positions(afterDelete) == [.alone, .first, .last])
        #expect(positions(afterDelete.filter { $0.id != "s2" }) == [.alone, .alone])
    }

    /// Another author breaks the run — the viewer's own messages ("You")
    /// follow the same rule, and form runs of their own.
    @Test func anotherAuthorStartsANewRun() {
        let messages = [
            Self.message("s1", at: 0), Self.message("t1", from: Self.tom, at: 10), Self.message("s2", at: 20),
            Self.message("m1", from: Self.me, at: 30), Self.message("m2", from: Self.me, at: 40),
            Self.message("s3", at: 50),
        ]
        #expect(positions(messages) == [.alone, .alone, .alone, .first, .last, .alone])
    }

    /// A line that is not a message stands between two of one author's: two
    /// runs, and the line itself in none.
    @Test func aSystemLineBreaksTheRun() {
        let messages = [
            Self.message("s1", at: 0), Self.message("created", from: ProfileID(""), at: 10, system: true),
            Self.message("s2", at: 20),
        ]
        #expect(positions(messages) == [.alone, nil, .alone])
    }

    /// A message of the viewer's that did not send keeps its name line: its
    /// red mark stands there, in the hour's place. One on its way joins the
    /// run, so its delivered copy takes its place without a jump.
    @Test func aFailedMessageOfTheViewersOpensARun() {
        let messages = [
            Self.message("m1", from: Self.me, at: 0),
            Self.message("failed", from: Self.me, at: 10, delivery: .failed),
            Self.message("sending", from: Self.me, at: 20, delivery: .sending),
        ]
        #expect(positions(messages) == [.alone, .first, .last])
    }

    /// A channel signs every post itself (#2215): posts by different admins
    /// read as one author's.
    @Test func aChannelsPostsAreOneAuthors() {
        let messages = [Self.message("p1", at: 0), Self.message("p2", from: Self.tom, at: 10)]
        #expect(positions(messages, isChannel: true) == [.first, .last])
        #expect(positions(messages) == [.alone, .alone])
    }
}
