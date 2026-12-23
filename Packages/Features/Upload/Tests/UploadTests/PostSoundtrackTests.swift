import CoreModels
import Foundation
import MediaPlayback
import Testing
@testable import Upload

/// One sound for the whole post (#3113): which posts hold which sound, and that
/// every page keeps saying the same one.
struct PostSoundtrackTests {
    private static let video = MediaLibraryItem(id: "v", kind: .video(duration: 9))
    private static let photo = MediaLibraryItem(id: "p", kind: .photo)
    private static let link = PostSoundLink(reference: PostSoundReference(id: "post-7", origin: .reused), origin: nil)

    private static func song(linked: Bool) -> VideoSoundtrack {
        VideoSoundtrack(
            fileURL: URL(fileURLWithPath: "/tmp/song.m4a"), title: "Song", startSeconds: 8, musicVolume: 0.5,
            originalVolume: 0.8, link: linked ? link : nil
        )
    }

    @Test func aVideoAloneHoldsAnySongAsItWasSet() {
        for linked in [true, false] {
            let song = Self.song(linked: linked)
            #expect(PostSoundtrack.laying(song, on: [Self.video])["v"]?.soundtrack == song)
        }
    }

    /// The link says nothing of a start or a level, and the clips play muted.
    @Test func photographsAndCollectionsNameASoundWhole() throws {
        for items in [[Self.photo], [Self.photo, Self.video]] {
            let edits = PostSoundtrack.laying(Self.song(linked: true), on: items)
            #expect(edits.count == items.count, "on every piece")
            let laid = try #require(edits["p"]?.soundtrack)
            #expect(laid.startSeconds == 0 && laid.musicVolume == 1 && laid.originalVolume == 0)
            #expect(PostSoundtrack.sound(in: edits)?.link == Self.link)
        }
    }

    @Test func aSongFromTheAuthorsFilesStaysOffWhatCannotHoldIt() {
        #expect(PostSoundtrack.laying(Self.song(linked: false), on: [Self.photo]).isEmpty)
        #expect(PostSoundtrack.laying(Self.song(linked: false), on: [Self.video, Self.photo]).isEmpty)
        #expect(PostSoundtrack.laying(nil, on: [Self.video]).isEmpty)
    }

    @Test func whatTheCaptureArrivesWearingIsKept() {
        var worn = MediaEdits()
        worn.filter = .noir
        let edits = PostSoundtrack.laying(Self.song(linked: true), on: [Self.video], over: ["v": worn])
        #expect(edits["v"]?.filter == .noir)
        #expect(edits["v"]?.soundtrack != nil)
    }

    /// A draft keeps every edit, and the choice can change under them (#3106).
    @Test func aPieceAddedLaterTakesTheSoundAndASongOfTheAuthorsLeavesACollection() {
        var edits = PostSoundtrack.laying(Self.song(linked: true), on: [Self.video])
        edits["v"]?.filter = .noir
        let both = PostSoundtrack.settled(edits, for: [Self.video, Self.photo])
        #expect(both["p"]?.soundtrack?.link == Self.link)
        #expect(both["v"]?.soundtrack == both["p"]?.soundtrack)
        #expect(both["v"]?.filter == .noir)

        let own = PostSoundtrack.laying(Self.song(linked: false), on: [Self.video])
        #expect(PostSoundtrack.settled(own, for: [Self.video]) == own)
        #expect(PostSoundtrack.settled(own, for: [Self.video, Self.photo]).isEmpty)
        // The sound of a piece no longer chosen is not this post's.
        #expect(PostSoundtrack.settled(own, for: [Self.photo])["p"] == nil)
        #expect(PostSoundtrack.settled([:], for: [Self.photo], opening: Self.song(linked: true))["p"]?.soundtrack != nil)
    }

    /// ⚠️ A photo added then taken out again must not leave the video muted under
    /// the sound, nor the sound at its start.
    @Test func aVideoAloneAgainHasTheCamerasSoundBackAsItWasChosen() {
        let song = Self.song(linked: true)
        let alone = PostSoundtrack.laying(song, on: [Self.video])
        let both = PostSoundtrack.settled(alone, for: [Self.video, Self.photo], opening: song)
        #expect(both["v"]?.soundtrack?.originalVolume == 0)

        #expect(PostSoundtrack.settled(both, for: [Self.video], opening: song)["v"]?.soundtrack == song)
    }

    /// The same levels, set by the author on a video that was always alone.
    @Test func aVideoItsAuthorMutedStaysMuted() {
        var song = Self.song(linked: true)
        (song.startSeconds, song.musicVolume, song.originalVolume) = (0, 1, 1)
        var muted = PostSoundtrack.laying(song, on: [Self.video])
        muted["v"]?.soundtrack?.originalVolume = 0

        #expect(PostSoundtrack.settled(muted, for: [Self.video], opening: song) == muted)
    }

    // MARK: - In the editor's session

    private func session() -> MediaEditSession {
        MediaEditSession(initial: PostSoundtrack.laying(Self.song(linked: true), on: [Self.photo, Self.video]), ids: ["p", "v"])
    }

    @Test func removingTheSoundOnOnePageRemovesItFromThePost() {
        let edits = session()
        edits.change("p") { $0.soundtrack = nil }
        #expect(PostSoundtrack.sound(in: edits.edits) == nil)
        #expect(!edits.canUndo("v"), "a step of the page it was done on, only")

        #expect(edits.undo("p") != nil)
        #expect(edits.edits(for: "v").soundtrack?.link == Self.link, "back on every page")
    }

    /// ⚠️ A crop undone on one page must not bring back a sound removed on
    /// another.
    @Test func aStepBackOnAnotherPageLeavesTheSoundAlone() {
        let edits = session()
        edits.change("v") { $0.fit = .fit }
        edits.change("p") { $0.soundtrack = nil }
        #expect(edits.undo("v") != nil)
        #expect(edits.edits(for: "v").fit == .fill)
        #expect(PostSoundtrack.sound(in: edits.edits) == nil)
        #expect(edits.redo("v") != nil)
        #expect(PostSoundtrack.sound(in: edits.edits) == nil)
    }
}
