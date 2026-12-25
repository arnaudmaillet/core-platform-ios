import CoreModels
import Foundation
import Testing
@testable import Feed
@testable import ThreadKit

/// A voice post's page (#2207): the model carries the voice its card plays
/// (`PostGridListRowCell+Voice`, its own tests in PostGrid and VoiceKitUI).
@MainActor
struct VoicePostPageTests {
    private let voice = PostVoice(assetID: "voice-post-hike", url: URL(fileURLWithPath: "/tmp/hike.m4a"),
                                  duration: 12.6, waveform: Array(repeating: 14, count: 100))

    private func entry(caption: String, voice: PostVoice?) -> FeedEntry {
        FeedEntry(
            post: Post(id: PostID("p-voice"), authorID: ProfileID("prof-1"), caption: caption, attachments: [],
                       publishedAt: Date(timeIntervalSince1970: 1_800_000_000), voice: voice),
            author: AuthorSummary(id: ProfileID("prof-1"), handle: "ava", displayName: "Ava Moreau", avatarURL: nil)
        )
    }

    @Test func theModelCarriesTheVoiceOnlyWithTheFlag() {
        let speaking = PostDetailDisplayModel(entry: entry(caption: "", voice: voice), showsVoice: true)
        #expect(speaking.voice == voice)
        #expect(speaking.caption.isEmpty && !speaking.hasMedia)
        let off = PostDetailDisplayModel(entry: entry(caption: "", voice: voice), showsVoice: false)
        #expect(off.voice == nil, "the flag off drew a voice")
    }
}
