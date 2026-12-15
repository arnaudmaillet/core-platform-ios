import CoreModels
import FeedInterface
import Foundation
import MediaPlayback
import Testing
@testable import Feed

/// What the map's heard face plays of a post (#2769): a single clip by its
/// clip, a photograph or a carousel by its track, a voice post by its voice
/// (#2952), a text post by nothing — nor anything under Autoplay off or Low
/// Power Mode.
struct MapHeardTests {
    private static let track = URL(string: "https://example.com/song.m4a")!

    private static let voiceFile = URL(fileURLWithPath: "/voices/v.m4a")

    private static func entry(_ mimes: [String], voice: Bool = false, voiceURL: URL? = nil) -> FeedEntry {
        FeedEntry(
            post: Post(
                id: PostID("post-1"), authorID: ProfileID("prof-1"), caption: "",
                attachments: mimes.enumerated().map { index, mime in
                    MediaAttachment(
                        url: URL(string: "https://example.com/\(index).\(mime.hasPrefix("video") ? "mp4" : "jpg")"),
                        thumbnailURL: nil, mimeType: mime, pixelWidth: 720, pixelHeight: 1280
                    )
                },
                publishedAt: Date(timeIntervalSince1970: 0),
                voice: voice ? PostVoice(assetID: "v", url: voiceURL, duration: 4, waveform: []) : nil
            ),
            author: AuthorSummary(id: ProfileID("prof-1"), handle: "ava", displayName: "Ava", avatarURL: nil)
        )
    }

    private static func heard(_ entry: FeedEntry, track: URL? = Self.track, autoplays: Bool = true,
                              lowPower: Bool = false, voices: Bool = false) -> MapHeard? {
        MapHeard.of(entry, track: track, autoplays: autoplays, lowPowerMode: lowPower, voices: voices)
    }

    @Test func aSingleClipIsHeardByItsClipUnderThePostsScope() {
        #expect(Self.heard(Self.entry(["video/mp4"]))
            == .clip(url: URL(string: "https://example.com/0.mp4")!, scope: "post-1"))
        #expect(Self.heard(Self.entry(["video/mp4"]))?.sound == .clip)
    }

    @Test func aPhotographOrACarouselIsHeardByItsTrack() {
        #expect(Self.heard(Self.entry(["image/jpeg"])) == .track(Self.track))
        #expect(Self.heard(Self.entry(["video/mp4", "image/jpeg"])) == .track(Self.track))
        #expect(Self.heard(Self.entry(["image/jpeg"]))?.sound == .track)
        // No track: nothing to hear.
        #expect(Self.heard(Self.entry(["image/jpeg"]), track: nil) == nil)
    }

    @Test func aTextPostOrAVoicePostNotDrawnIsNeverHeard() {
        #expect(Self.heard(Self.entry([])) == nil)
        #expect(Self.heard(Self.entry([], voice: true)) == nil)
        #expect(Self.heard(Self.entry(["image/jpeg"], voice: true)) == nil)
    }

    /// A voice post — a text post whose caption speaks — plays its voice
    /// when heard (#2952), as a track, while voice posts are drawn; muted at
    /// launch by the track's own rules (#2929, `HeardSoundRules`). A media
    /// whose caption speaks, a voice with no file, or voice posts not drawn:
    /// nothing.
    @Test func aVoicePostIsHeardByItsVoiceWhileVoicePostsAreDrawn() {
        let spoken = Self.entry([], voice: true, voiceURL: Self.voiceFile)
        #expect(Self.heard(spoken, voices: true) == .track(Self.voiceFile))
        #expect(Self.heard(spoken, voices: true)?.sound == .track)
        #expect(Self.heard(spoken, voices: false) == nil, "drawn as the text post it is")
        #expect(Self.heard(Self.entry([], voice: true), voices: true) == nil, "no file")
        #expect(Self.heard(Self.entry(["image/jpeg"], voice: true, voiceURL: Self.voiceFile), voices: true) == nil)
        #expect(Self.heard(spoken, autoplays: false, voices: true) == nil)
        #expect(Self.heard(spoken, lowPower: true, voices: true) == nil)
    }

    @Test func autoplayOffOrLowPowerModeHearsNothing() {
        #expect(Self.heard(Self.entry(["video/mp4"]), autoplays: false) == nil)
        #expect(Self.heard(Self.entry(["video/mp4"]), lowPower: true) == nil)
        #expect(Self.heard(Self.entry(["image/jpeg"]), lowPower: true) == nil)
    }
}

/// The heard sound's one fade (#2769): a new fade lands the one before it
/// at once — its completion runs — and starts from where it was.
@MainActor
struct HeardSoundFadeTests {
    @Test func aNewFadeLandsTheOneBefore() {
        let fade = HeardSoundFade()
        var applied: [Float] = []
        var released = 0
        fade.fade(to: 1, over: 10, apply: { applied.append($0) }, completion: { released += 1 })
        #expect(released == 0)
        fade.fade(to: 0, over: 0, apply: { applied.append($0) })
        #expect(released == 1, "the first fade's completion never ran")
        #expect(applied == [1, 0])
        #expect(fade.level == 0)
    }

    @Test func aFadeOfNoTimeLandsAtOnce() {
        let fade = HeardSoundFade()
        var level: Float = -1
        var done = false
        fade.fade(to: 0.5, over: 0, apply: { level = $0 }, completion: { done = true })
        #expect(level == 0.5 && done)
    }
}

/// The rules the heard face goes by (#2769): another app's audio always
/// wins on the map.
@MainActor
struct HeardSoundRulesTests {
    @Test func anotherAppsAudioKeepsTheMapSilent() {
        let session = FeedSoundSession(otherAudioPlaying: { false }, observe: { _ in nil }, tick: { _ in nil })
        var rules = HeardSoundRules(session: session)
        rules.otherAudioPlaying = { true }
        #expect(!rules.mayTakeSound)
        rules.otherAudioPlaying = { false }
        #expect(rules.mayTakeSound)
    }

    /// The viewer's mute on the map (#2929): the face plays its picture,
    /// silent, until it is lifted.
    @Test func theViewersMuteKeepsTheMapSilent() {
        let session = FeedSoundSession(otherAudioPlaying: { false }, observe: { _ in nil }, tick: { _ in nil })
        var rules = HeardSoundRules(session: session)
        rules.otherAudioPlaying = { false }
        session.setMutedByChoice(true)
        #expect(!rules.mayTakeSound)
        session.setMutedByChoice(false)
        #expect(rules.mayTakeSound)
    }
}
