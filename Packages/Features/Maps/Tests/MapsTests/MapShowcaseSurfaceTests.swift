import CoreModels
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import Maps

/// A channel's showcase on the map (#2216, part 2): its pin is a text pin
/// with the channel's megaphone (the mark, on a 44 pt disc), and none of it
/// with the switch off. (Its text bubble went with #2688.)
@MainActor
struct MapShowcaseSurfaceTests {
    private static let channel = ChannelEmbed(
        conversationID: ConversationID("ch-printroom"), name: "Print room", description: "Darkroom hours.",
        subscriberCount: 820, visibility: .public, viewerState: .none
    )

    private func pin(kind: MapPin.Kind = .text, embed: PostEmbed? = .channel(channel), voice: PostVoice? = nil) -> MapPin {
        MapPin(postID: PostID("p-showcase"), latitude: 48.85, longitude: 2.35, thumbnailURL: nil, kind: kind,
               voice: voice, embed: embed)
    }

    // MARK: - The pin

    @Test func aShowcasePinIsATextPinWithTheMegaphone() {
        #expect(pin().wearsChannelMark(showsEmbed: true))
        #expect(!pin().wearsChannelMark(showsEmbed: false), "the switch off drew a mark")
        #expect(!pin(embed: nil).wearsChannelMark(showsEmbed: true))
        #expect(!pin(kind: .photo).wearsChannelMark(showsEmbed: true))
    }

    @Test func theMarkerWearsTheMarkAndSaysSo() {
        let pipeline = ImagePipeline(fetcher: PlaceholderImageFetcher())
        let view = MapMarkerView()
        view.configure(with: pin(), imagePipeline: pipeline, showsEmbed: true)
        #expect(view.debugWearsChannelMark)
        #expect(!view.debugWearsVoiceMark)
        #expect(view.accessibilityValue == "Channel Print room, 820 subscribers")
        view.configure(with: pin(), imagePipeline: pipeline, showsEmbed: false)
        #expect(!view.debugWearsChannelMark, "the switch off drew a mark")
        #expect(view.accessibilityValue == nil)
    }

    @Test func theChannelsMarkOutranksTheVoices() {
        let voice = PostVoice(assetID: "v", url: URL(fileURLWithPath: "/tmp/v.m4a"), duration: 12,
                              waveform: Array(repeating: 10, count: 100))
        let pipeline = ImagePipeline(fetcher: PlaceholderImageFetcher())
        let view = MapMarkerView()
        view.configure(with: pin(voice: voice), imagePipeline: pipeline, showsVoice: true, showsEmbed: true)
        #expect(view.debugWearsChannelMark)
        #expect(!view.debugWearsVoiceMark, "one plate, two glyphs")
    }
}
