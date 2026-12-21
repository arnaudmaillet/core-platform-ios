import CoreModels
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import Maps

/// A channel's showcase on the map (#2216, part 2): its pin is a text pin
/// with the channel's megaphone (the mark, on a 44 pt disc), and none of it
/// with the switch off. (Its text bubble went with #2688.) A tap opens the
/// channel itself, not the post about it (#3053).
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

    // MARK: - The tap (#3053)

    /// A showcase's pin opens its channel — the pin's card's, with the
    /// post's author and words when the map has read them; any other pin,
    /// or the switch off, opens the post as before.
    @Test func aShowcasePinOpensItsChannel() {
        let author = MapPostAuthor(
            profileID: ProfileID("leo"), name: "Leo Marchetti", handle: "leo", avatarURL: nil, publishedAt: nil,
            caption: "Ask to join and I'll let you in."
        )
        let opening = MapsViewController.showcaseOpening(of: pin(), author: author, showsEmbed: true)
        #expect(opening?.channel == Self.channel)
        #expect(opening?.pitch?.line == "Leo: Ask to join and I'll let you in.")
        #expect(MapsViewController.showcaseOpening(of: pin(), author: nil, showsEmbed: true)?.pitch == nil,
                "an unread post's words came from somewhere")
        #expect(MapsViewController.showcaseOpening(of: pin(), author: author, showsEmbed: false) == nil)
        #expect(MapsViewController.showcaseOpening(of: pin(embed: nil), author: author, showsEmbed: true) == nil)
        #expect(MapsViewController.showcaseOpening(of: pin(kind: .photo), author: author, showsEmbed: true) == nil)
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
