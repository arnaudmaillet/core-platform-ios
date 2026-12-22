import CoreModels
import CoreStorage
import Feed
import Foundation
import MediaCore
import MediaPlayback
import PostSurfaces

// "Save to Photos" on a post (#3111): the one instance the window's trait
// holds (`PostMediaSavesTrait`).
extension AppContainer {
    func makePostMediaSaves() -> PostMediaSaves {
        let pictures = makeImageFetcher()
        return PostMediaSaves(
            saver: MediaSaver(
                // The picture's own bytes, never the pipeline's: it holds what
                // screens draw, decoded at their size.
                fetchPicture: { try await pictures.fetchImageData(for: $0) },
                films: makeVideoSource()
            ),
            read: { [feedRepository] id in try await feedRepository.revalidatePost(id) },
            viewer: { [storageScope] in
                guard case .member(_, let profile?) = storageScope.owner else { return nil }
                return ProfileID(profile)
            }
        )
    }
}
