import CoreModels
import DesignSystem
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import Feed
@testable import PostSurfaces

/// The post's author pill (#2145, #2594): a tap hands over the shown author,
/// whose profile the host pushes; a pill takes no hold.
@MainActor
struct SnapAuthorTapTests {
    @Test func aTapHandsOverTheShownAuthor() {
        let pill = SnapAuthorIdentityView()
        let ada = ProfileID("prof-ada")
        pill.setPerson(id: ada, name: "Ada", meta: "@ada", avatarURL: nil, pipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()), animated: true)
        var tapped: [ProfileID] = []
        pill.onAuthorTapped = { tapped.append($0) }
        pill.debugTap()
        #expect(tapped == [ada])
    }

    /// No hold, and no "Open profile" for VoiceOver: its activation is the
    /// tap (#2594).
    @Test func aPillTakesNoHold() {
        let pill = SnapAuthorIdentityView()
        pill.onAuthorTapped = { _ in }
        let recognizers = pill.gestureRecognizers ?? []
        #expect(!recognizers.contains { $0 is UILongPressGestureRecognizer }, "the pill still takes a hold")
        #expect(pill.accessibilityCustomActions?.isEmpty ?? true)
    }
}
