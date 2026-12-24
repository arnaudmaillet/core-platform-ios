import CoreStorage
import FeedInterface
import Foundation
import MapsInterface
import MediaPlayback
@testable import Upload

extension PostDraftStore {
    /// Drafts of the test's own: never the app's, nor another test's.
    static func forTest(scope: StorageScope = StorageScope()) -> PostDraftStore {
        PostDraftStore(name: "post-drafts-test-\(UUID().uuidString)", scope: scope)
    }
}

extension UploadFeatureBuilder {
    /// The builder with an outbox of its own over the same drafts, reading
    /// `library` when the test has one.
    init(
        testing composer: any PostComposing, textPostScreens: @escaping () -> any TextPostScreenBuilding,
        placeChoosers: (any PostPlaceChooserBuilding)? = nil, drafts: PostDraftStore = .forTest(),
        library: (any MediaLibraryRecalling)? = nil
    ) {
        self.init(
            composer: composer, textPostScreens: textPostScreens, fakeLibraryClips: nil,
            placeChoosers: placeChoosers ?? FakePlaceChoosers(), drafts: drafts,
            outbox: PostOutbox(
                publisher: PostPublisher(composer: composer, photoLibrary: PhotoLibrarySaver()), drafts: drafts.media,
                makeLibrary: { library ?? UploadLibrary.make(fakeClips: nil) },
                surroundings: FakeSurroundings()
            )
        )
    }
}

/// A phone a test holds: its network, and whether the app is in front.
@MainActor
final class FakeSurroundings: OutboxSurroundings {
    var isOnline = true { didSet { if !isOnline { interruptions += 1 }; onChange?() } }
    var isInBackground = false { didSet { if isInBackground { interruptions += 1 }; onChange?() } }
    private(set) var interruptions = 0
    var onChange: (() -> Void)?
    /// What the outbox asked for: background time, and each wait before a try.
    private(set) var holdsTime = false
    private(set) var pauses: [Duration] = []

    func holdBackgroundTime(_ isNeeded: Bool) { holdsTime = isNeeded }
    func pause(_ delay: Duration) async throws {
        pauses.append(delay)
        await Task.yield()
    }
}
