import Testing
@testable import CoreModels

/// THE LINE UNDER A PERSON'S NAME (#3035, moved beside `FollowRelation` by
/// #3041): one mapping from where the viewer stands with them to one line —
/// "👥 Friends", "Follows you", "@handle" — read by the media page's author
/// line, the lists' band (#3036) and the app's person pill (#3041).
struct AuthorContextLineTests {
    /// The single most useful fact, in the issue's order: friends, then a
    /// follower, then the handle for everyone else — and while the relation
    /// is not known yet.
    @Test(arguments: [
        (FollowRelation?.some(.mutual), AuthorContextLine.friends),
        (.followedBy, .followsYou),
        (.notFollowing, .handle),
        (.following, .handle),
        (.requested, .requested),
        (.viewer, .handle),
        (.blocked, .handle),
        (nil, .handle),
    ])
    func eachRelationHasItsLine(_ relation: FollowRelation?, _ line: AuthorContextLine) {
        #expect(AuthorContextLine(relation: relation) == line)
    }

    @Test func theLinesWordsAndGlyph() {
        #expect(AuthorContextLine.friends.words(handle: "tessa") == "Friends")
        #expect(AuthorContextLine.friends.showsFriendsGlyph)
        #expect(AuthorContextLine.followsYou.words(handle: "noah") == "Follows you")
        #expect(!AuthorContextLine.followsYou.showsFriendsGlyph)
        #expect(AuthorContextLine.handle.words(handle: "rita.moreno") == "@rita.moreno")
        #expect(!AuthorContextLine.handle.showsFriendsGlyph)
        #expect(AuthorContextLine.handle.words(handle: "") == nil, "an orphaned @ for a post with no handle")
        // A request pending: the line says it, where the Follow has gone (2026-12-19).
        #expect(AuthorContextLine.requested.words(handle: "ava") == "Requested")
        #expect(AuthorContextLine.requested.spoken(handle: "ava") == "follow requested")
        #expect(!AuthorContextLine.requested.showsFriendsGlyph)
    }

    /// With an age after it, as the band draws it (#3036); without one, as
    /// the media page does; the age alone when there are no words.
    @Test(arguments: [
        (AuthorContextLine.friends, "2h" as String?, "Friends · 2h" as String?),
        (.followsYou, "3d", "Follows you · 3d"),
        (.handle, "5h", "@rita.moreno · 5h"),
        (.friends, nil, "Friends"),
        (.followsYou, nil, "Follows you"),
        (.handle, nil, "@rita.moreno"),
        (.handle, "", "@rita.moreno"),
    ])
    func theLineWithAndWithoutAnAge(_ line: AuthorContextLine, _ age: String?, _ text: String?) {
        #expect(line.text(handle: "rita.moreno", age: age) == text)
    }

    @Test func noHandleKeepsTheAgeAlone() {
        #expect(AuthorContextLine.handle.text(handle: "", age: "2h") == "2h")
        #expect(AuthorContextLine.handle.text(handle: "", age: nil) == nil)
        #expect(AuthorContextLine.followsYou.text(handle: "", age: "2h") == "Follows you · 2h")
    }

    /// VoiceOver reads the name and the line as one element.
    @Test func voiceOverReadsTheNameAndTheLine() {
        #expect(AuthorContextLine.followsYou.spokenIdentity(name: "Noah Brandt", handle: "noah") == "Noah Brandt, follows you")
        #expect(AuthorContextLine.friends.spokenIdentity(name: "Tessa Lima", handle: "tessa") == "Tessa Lima, friend")
        #expect(AuthorContextLine.handle.spokenIdentity(name: "Rita Moreno", handle: "rita.moreno") == "Rita Moreno, @rita.moreno")
        #expect(AuthorContextLine.followsYou.spokenIdentity(name: "Noah Brandt", handle: "noah", spokenAge: "3 days ago")
                == "Noah Brandt, follows you, 3 days ago")
    }
}
