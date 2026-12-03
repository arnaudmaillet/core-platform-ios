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
