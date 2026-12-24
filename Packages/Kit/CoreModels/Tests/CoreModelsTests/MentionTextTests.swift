import CoreModels
import Testing

/// A mention is a link on the wire and `@handle` to everyone (#3134).
struct MentionTextTests {
    private let ann = MentionedPerson(handle: "ann.b", profileID: ProfileID("0193d0a4-7c1e-7c55-8f2b-2f6f0a1b2c3d"))
    private let kenji = MentionedPerson(handle: "Kenji_dev", profileID: ProfileID("0193d0a4-7c1e-7c55-8f2b-2f6f0a1b2c3e"))

    @Test func theLinkIsTheServersOwn() {
        #expect(ann.link == "[@ann.b](profile:0193d0a4-7c1e-7c55-8f2b-2f6f0a1b2c3d)")
    }

    @Test func aCaptionIsReadWithoutItsLinks() {
        let wire = "Hi \(ann.link), and \(kenji.link)! 🎉\nSee \(ann.link)."
        #expect(MentionText.shown(wire) == "Hi @ann.b, and @Kenji_dev! 🎉\nSee @ann.b.")
        #expect(MentionText.people(in: wire) == [ann, kenji])
    }

    @Test(arguments: [
        "", "Just words", "@ann.b", "[a link](https://example.com)", "[@ann.b]", "[@ann.b](profile:)",
        "[@ann.b](profile:0193d0a4", "](profile:x)", "$1 and \\1",
    ])
    func anythingElseIsLeftAsItIs(_ caption: String) {
        #expect(MentionText.shown(caption) == caption)
        #expect(MentionText.people(in: caption).isEmpty)
    }

    @Test func readingTwiceChangesNothing() {
        let once = MentionText.shown("\(ann.link) \(kenji.link)")
        #expect(MentionText.shown(once) == once)
    }
}
