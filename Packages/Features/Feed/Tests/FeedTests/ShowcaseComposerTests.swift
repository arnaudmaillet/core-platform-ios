import CoreModels
import FeedInterface
import TestSupport
import Testing
import UIKit
@testable import Feed

/// A channel shared as a post (#2216, behind `-channels`): its card under the
/// words of the writing page, which goes straight out and holds the page until
/// it is.
@MainActor
struct ShowcaseComposerTests {
    private typealias ID = TextPostComposerViewController.ItemID

    private let embed = PostEmbed.channel(ChannelEmbed(
        conversationID: ConversationID("ch-daily"), name: "Daily light", description: "Tonight's light.",
        subscriberCount: 820, viewerState: .member
    ))

    private func card(of host: TextPostPageFixture) -> ShowcaseAttachmentView? {
        TextPostPageFixture.all(ShowcaseAttachmentView.self, in: host.page.view).first
    }

    /// The card alone is a post; its own action would leave the page.
    @Test func thePageOpensWithTheFullCard() throws {
        let host = try TextPostPageFixture(attaching: embed)
        defer { host.window.isHidden = true }
        let attachment = try #require(card(of: host), "no card attached")
        #expect(attachment.card.embed == embed && attachment.card.size == .full)
        #expect(!attachment.card.isUserInteractionEnabled)
        #expect(host.item(ID.post)?.isEnabled == true)
        let text = try #require(TextPostPageFixture.all(UITextView.self, in: host.page.view).first)
        host.window.layoutIfNeeded()
        #expect(text.convert(text.bounds, to: nil).maxY <= attachment.convert(attachment.bounds, to: nil).minY + 0.5)
    }

    /// On its way, the page takes nothing more and says so; then it closes.
    @Test func postingHoldsThePageUntilTheCardIsOut() async throws {
        let host = try TextPostPageFixture(attaching: embed)
        defer { host.window.isHidden = true }
        let choice = PostPlaceChoice(place: TextPostPageFixture.bercy, level: .city)
        host.place.choice = choice
        host.write("The channel for tonight's light")
        host.publisher.hold()
        host.page.post()
        #expect(await settle { host.publisher.calls.count == 1 })
        #expect(host.item(ID.drafts) == nil && host.item(ID.cancel)?.isEnabled == false)
        #expect(host.closes.count == 0)

        host.publisher.release()
        #expect(await settle { host.closes.count == 1 })
        #expect(host.publisher.calls == [
            .showcase("The channel for tonight's light", embed, choice, by: "prof-me")
        ])
    }

    /// Nothing stores a card: a failure leaves it on the page with its words.
    @Test func aFailureLosesNeitherTheCardNorTheWords() async throws {
        let host = try TextPostPageFixture(attaching: embed)
        defer { host.window.isHidden = true }
        host.publisher.fail(with: URLError(.notConnectedToInternet))
        host.write("Words")
        host.page.post()
        #expect(await settle { host.asked != nil })
        #expect(host.closes.count == 0 && host.page.field.text == "Words" && card(of: host) != nil)
        #expect(host.item(ID.cancel)?.isEnabled == true && host.item(ID.drafts) != nil)
        #expect(host.item(ID.post)?.isEnabled == true)
    }

    @Test func removingTheCardLeavesATextPost() async throws {
        let host = try TextPostPageFixture(attaching: embed)
        defer { host.window.isHidden = true }
        card(of: host)?.debugRemove()
        #expect(card(of: host) == nil && host.item(ID.post)?.isEnabled == false)
        host.write("Just words")
        host.page.post()
        #expect(await settle { host.closes.count == 1 })
        #expect(host.publisher.calls == [.post("Just words", seconds: nil, PostPlaceChoice(), by: "prof-me")])
    }

    /// `-channels` off: the page opens plain, as the "+" menu's.
    @Test func withTheFlagOffNoCardIsAttached() throws {
        let host = try TextPostPageFixture(attaching: embed, showsEmbeds: false)
        defer { host.window.isHidden = true }
        #expect(card(of: host) == nil && host.page.embed == nil)
    }
}
