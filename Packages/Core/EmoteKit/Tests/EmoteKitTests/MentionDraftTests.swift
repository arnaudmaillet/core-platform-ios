import CoreModels
import EmoteKit
import Testing

/// Picked people become the server's mention links on the way out (#3134).
struct MentionDraftTests {
    private let ann = MentionedPerson(handle: "ann.b", profileID: ProfileID("0193d0a4-7c1e-7c55-8f2b-2f6f0a1b2c3d"))
    private let kenji = MentionedPerson(handle: "kenji", profileID: ProfileID("0193d0a4-7c1e-7c55-8f2b-2f6f0a1b2c3e"))

    private func draft(_ people: MentionedPerson...) -> MentionDraft {
        var draft = MentionDraft()
        for person in people { draft.pick(handle: person.handle, profileID: person.profileID) }
        return draft
    }

    @Test func everyPickedHandleIsLinkedAndATypedOneIsNot() {
        let caption = draft(ann, kenji).caption(for: "🎉 @ann.b, @kenji and @someone. Again @ann.b!")
        #expect(caption == "🎉 \(ann.link), \(kenji.link) and @someone. Again \(ann.link)!")
        #expect(draft().caption(for: "hi @ann.b") == "hi @ann.b")
    }

    /// Another handle that starts the same, an address, a link: not hers.
    @Test func onlyTheWholeHandleIsHers() {
        let text = "@ann.bo a@ann.b site.com/@ann.b @@ann.b"
        #expect(draft(ann).caption(for: text) == text)
    }

    /// As it was typed, whatever the case it was picked in.
    @Test func theHandleKeepsTheCaseItWasTypedIn() {
        let typed = MentionedPerson(handle: "Ann.B", profileID: ann.profileID)
        #expect(draft(ann).caption(for: "@Ann.B") == typed.link)
    }

    /// Written, read, written again: a draft reopened or an edit saved untouched
    /// changes nothing.
    @Test func aCaptionSurvivesTheField() {
        let wire = "With \(ann.link) and \(kenji.link) 👋"
        #expect(MentionDraft(caption: wire).caption(for: MentionText.shown(wire)) == wire)
        #expect(MentionDraft().caption(for: wire) == wire, "a caption pasted whole loses nobody")
    }

    /// A mention never costs the post: past the server's limits the handle
    /// stays, as plain text.
    @Test func aLinkThatWouldNotFitIsLeftOut() {
        let filler = String(repeating: "a", count: PostLimits.captionScalars - 80)
        let caption = draft(ann, kenji).caption(for: filler + " @ann.b @kenji")
        #expect(caption == filler + " \(ann.link) @kenji")
        #expect(caption.unicodeScalars.count <= PostLimits.captionScalars)
    }

    @Test func atMostTwentyPeopleAreMentioned() {
        var draft = MentionDraft()
        for index in 0...PostLimits.mentions { draft.pick(handle: "user\(index)", profileID: ProfileID("id-\(index)")) }
        let text = (0...PostLimits.mentions).map { "@user\($0)" }.joined(separator: " ") + " @user0"
        let caption = draft.caption(for: text)
        #expect(MentionText.people(in: caption).count == PostLimits.mentions)
        #expect(caption.hasSuffix("@user20 [@user0](profile:id-0)"), "someone already mentioned still is")
    }
}
