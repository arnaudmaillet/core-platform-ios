import CoreModels
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import Maps

/// A voice post on the map (#2208): a voice pin is a text pin with the mic,
/// and none of it with the switch off. (Its text bubble went with #2688.)
@MainActor
struct MapVoicePostTests {
    private let voice = PostVoice(assetID: "voice-post-hike", url: URL(fileURLWithPath: "/tmp/hike.m4a"),
                                  duration: 12.6, waveform: Array(repeating: 14, count: 100))

    private func pin(kind: MapPin.Kind = .text, speaks: Bool = true) -> MapPin {
        MapPin(postID: PostID("p-voice"), latitude: 48.85, longitude: 2.35, thumbnailURL: nil, kind: kind,
               voice: speaks ? voice : nil)
    }

    // MARK: - The pin

    @Test func aVoicePinIsATextPinWithTheMic() {
        #expect(pin().wearsVoiceMark(showsVoice: true))
        #expect(!pin().wearsVoiceMark(showsVoice: false), "the switch off drew a mic")
        #expect(!pin(speaks: false).wearsVoiceMark(showsVoice: true))
        #expect(!pin(kind: .photo).wearsVoiceMark(showsVoice: true))
    }

    // MARK: - The faces (#3045)

    /// The faces ask the marker's question: with voice posts off, a text
    /// pin whose caption speaks wears no waveform — its post opens with no
    /// voice; on, it does. A clip's mark and the lock don't depend on it.
    @Test func aFaceWearsTheVoiceBadgeOnlyWhileVoicePostsAreDrawn() {
        #expect(MapFaceBadge.of(dress: .neutral, pin: pin(), showsVoice: false) == nil,
                "voice posts off, the face still wore the waveform")
        #expect(MapFaceBadge.of(dress: .neutral, pin: pin(), showsVoice: true) == .voice)
        #expect(MapFaceBadge.of(dress: .neutral, pin: pin(speaks: false), showsVoice: true) == nil)
        #expect(MapFaceBadge.of(dress: .neutral, pin: pin(kind: .video), showsVoice: false) == .video)
        #expect(MapFaceBadge.of(dress: MapMarkerDress(badge: .lock), pin: pin(), showsVoice: true) == .lock)
    }

    /// The heard text tile the same way: its words alone with voice posts
    /// off — no voice panel — and the panel with them on.
    @Test func theHeardTextTileWearsTheVoicePanelOnlyWhileVoicePostsAreDrawn() throws {
        let post = MapPostAuthor(profileID: ProfileID("u-1"), name: "Ana", handle: nil, avatarURL: nil,
                                 publishedAt: nil, caption: "Up on the ridge", voice: voice)
        var panels = 0
        let off = try #require(MapsViewController.textTileSource(of: post, pin: pin(), showsVoice: false) { _ in
            panels += 1
            return nil
        })
        #expect(!off.hasVoice && off.text == "Up on the ridge" && panels == 0,
                "voice posts off, the tile still wore the voice panel")
        let on = try #require(MapsViewController.textTileSource(of: post, pin: pin(), showsVoice: true) { _ in
            panels += 1
            return nil
        })
        #expect(on.hasVoice && panels == 1)
        // A voice alone, no words: nothing to show with voice posts off.
        var silent = post
        silent.caption = ""
        #expect(MapsViewController.textTileSource(of: silent, pin: pin(), showsVoice: false) { _ in nil } == nil)
        #expect(MapsViewController.textTileSource(of: silent, pin: pin(), showsVoice: true) { _ in nil }?.hasVoice
            == true)
    }

    @Test func theMarkerWearsTheMicAndSaysSo() {
        let pipeline = ImagePipeline(fetcher: PlaceholderImageFetcher())
        let view = MapMarkerView()
        view.configure(with: pin(), imagePipeline: pipeline, showsVoice: true)
        #expect(view.debugWearsVoiceMark)
        #expect(view.accessibilityValue == "Voice post, 13 seconds")
        view.configure(with: pin(), imagePipeline: pipeline, showsVoice: false)
        #expect(!view.debugWearsVoiceMark)
        #expect(view.accessibilityValue == nil)
    }
}
