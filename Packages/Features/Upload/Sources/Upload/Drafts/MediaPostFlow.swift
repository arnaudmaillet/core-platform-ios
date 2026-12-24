import CoreModels
import CoreStorage
import MapsInterface
import UIKit

/// One presentation of the upload flow: the post being made, the libraries its
/// screens read, and what keeps it on disk.
///
/// ⚠️ ONE LIBRARY FOR THE WHOLE FLOW, NOT ONE PER SCREEN. A library answers for
/// the items it has listed, by identifier: an editor handed one of its own
/// would ask it for pictures it has never seen, and draw nothing at all.
///
/// ⚠️ TWO OF THEM, EACH FOR ITS OWN SCREENS. What the camera caught is read
/// from the draft's files (`CapturedMediaLibrary`), what was picked from the
/// device's library; `library(for:)` says which.
@MainActor
final class MediaPostFlow {
    let draft: PostDraft
    let library: any MediaLibraryRecalling
    let captures: CapturedMediaLibrary
    let keeper: DraftKeeper

    convenience init(
        library: any MediaLibraryRecalling, work: MediaDraftWork, places: any PostPlaceChooserBuilding
    ) {
        self.init(
            library: library, work: work, draft: PostDraft(placeChoosers: places),
            captures: CapturedMediaLibrary(devicePlace: { places.devicePlace })
        )
    }

    private init(
        library: any MediaLibraryRecalling, work: MediaDraftWork, draft: PostDraft, captures: CapturedMediaLibrary
    ) {
        self.draft = draft
        self.library = library
        self.captures = captures
        keeper = DraftKeeper(draft: draft, work: work, captures: captures, library: library)
    }

    /// Whether what was chosen came from the camera.
    var holdsCaptures: Bool { draft.items.contains { captures.url(for: $0.id) != nil } }

    /// The library that serves `items`.
    func library(for items: [MediaLibraryItem]) -> any MediaLibraryReading {
        items.contains { captures.url(for: $0.id) != nil } ? captures : library
    }

    // MARK: - From a stored post

    /// The flow of a post taken up again, and the screens under the author.
    struct Restored {
        let flow: MediaPostFlow
        /// Where it stopped, or the nearest screen that still has something to
        /// show.
        let step: StoredPost.Step
    }

    /// `isSaved`: `work` is a copy of a draft from the list, unchanged so far.
    static func restore(
        _ work: MediaDraftWork, library: any MediaLibraryRecalling, places: any PostPlaceChooserBuilding, isSaved: Bool
    ) async throws -> Restored {
        let read = try await RestoredPost.read(work.folder, library: library, places: places)
        let flow = MediaPostFlow(library: library, work: work, draft: read.draft, captures: read.captures)
        let step = flow.landing(from: read.step)
        flow.keeper.didOpen(at: step, isSaved: isSaved)
        flow.keeper.notice = read.notice
        return Restored(flow: flow, step: step)
    }

    /// `step`, unless there is nothing left to show there.
    private func landing(from step: StoredPost.Step) -> StoredPost.Step {
        let hasClips = !draft.take.clips.isEmpty
        if draft.items.isEmpty { return hasClips ? .camera : .selection }
        // More than a post holds (a draft from before the limit, #3134): only
        // the library can take some of them out.
        if PostRules.refusal(items: draft.items.count) != nil, !holdsCaptures { return .selection }
        switch step {
        case .editor, .details: return step
        case .camera where hasClips: return .camera
        // A photograph taken and stepped back from: the camera keeps nothing
        // of it, the editor does.
        case .camera, .selection: return holdsCaptures ? .editor : .selection
        }
    }
}
