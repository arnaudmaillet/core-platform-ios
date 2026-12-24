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

    /// Reads the post `work` holds. No screen is involved: this is what a
    /// publish that runs without the flow starts from too (#3107).
    ///
    /// `isSaved`: `work` is a copy of a draft from the list, unchanged so far.
    static func restore(
        _ work: MediaDraftWork, library: any MediaLibraryRecalling, places: any PostPlaceChooserBuilding, isSaved: Bool
    ) async throws -> Restored {
        let folder = work.folder
        guard let data = try? folder.content() else { throw DraftOpenError.gone }
        let stored = try StoredPost.read(data)
        let found = try await recall(stored.items ?? [], from: library)

        let draft = PostDraft(placeChoosers: places)
        let captures = CapturedMediaLibrary(devicePlace: { places.devicePlace })
        var losses: Set<StoredPost.Loss> = []
        var missing = 0
        var items: [MediaLibraryItem] = []
        var edits: [String: MediaEdits] = [:]
        for item in stored.items ?? [] {
            let kind = item.videoSeconds.map { MediaLibraryItem.Kind.video(duration: $0) } ?? .photo
            if let name = item.file {
                let capture = MediaLibraryItem(id: item.id, kind: kind)
                guard FileManager.default.fileExists(atPath: folder.file(named: name).path) else {
                    missing += 1
                    continue
                }
                captures.restore(folder.file(named: name), as: capture, place: item.place)
                items.append(capture)
            } else if let asset = found[item.id] {
                items.append(asset)
            } else {
                missing += 1
                continue
            }
            if let made = item.edits?.edits(in: folder.file(named:)) {
                edits[item.id] = made.edits
                losses.formUnion(made.losses)
            }
        }
        draft.items = items
        draft.adopt(edits, for: items)
        draft.take = take(stored.take, in: folder)
        if let song = stored.presetSound {
            draft.presetSound = song.soundtrack(in: folder.file(named:))
            if draft.presetSound == nil { losses.insert(.song) }
        }
        draft.coverID = stored.coverID.flatMap { id in items.contains { $0.id == id } ? id : nil }
        draft.title = stored.title ?? ""
        draft.caption = stored.caption ?? ""
        draft.settings = stored.settings?.settings ?? draft.settings
        draft.placeChoice = stored.place
        if let keys = folder.publishKeys() { draft.keys.restore(keys) }

        let flow = MediaPostFlow(library: library, work: work, draft: draft, captures: captures)
        let step = flow.landing(from: stored.step.flatMap(StoredPost.Step.init(rawValue:)) ?? .selection)
        flow.keeper.didOpen(at: step, isSaved: isSaved)
        flow.keeper.notice = notice(missing: missing, nothingLeft: items.isEmpty, losses: losses)
        return Restored(flow: flow, step: step)
    }

    /// The library's items behind the stored references, by identifier.
    private static func recall(
        _ items: [StoredPost.Item], from library: any MediaLibraryRecalling
    ) async throws -> [String: MediaLibraryItem] {
        let ids = items.filter { $0.file == nil }.map(\.id)
        guard !ids.isEmpty else { return [:] }
        var access = library.access
        if access == .undetermined { access = await library.requestAccess() }
        // ⚠️ REFUSED IS NOT DELETED: opened without its pictures, and saved
        // again, the draft would lose them for good.
        guard access == .granted || access == .limited else { throw DraftOpenError.noPhotoAccess }
        let found = await library.recall(ids)
        return Dictionary(found.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private static func take(_ stored: StoredPost.Take?, in folder: MediaDraftFolder) -> DraftTake {
        var take = DraftTake()
        guard let stored else { return take }
        take.ratio = stored.ratio.flatMap(CaptureRatio.init(rawValue:)) ?? take.ratio
        take.filter = stored.filter.flatMap(MediaFilter.init(rawValue:)) ?? take.filter
        take.clips = stored.clips.compactMap { clip in
            let url = folder.file(named: clip.file)
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            return CaptureClip(url: url, duration: clip.seconds)
        }
        return take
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

    /// What the author is told when the draft did not come back whole.
    static func notice(missing: Int, nothingLeft: Bool, losses: Set<StoredPost.Loss>) -> String? {
        var parts: [String] = []
        if missing > 0, nothingLeft {
            parts.append("Its photos and videos can't be found any more. What you wrote is still here.")
        } else if missing > 0 {
            let what = missing == 1 ? "1 item can't be found" : "\(missing) items can't be found"
            parts.append("\(what) in your photos any more. The rest of your draft is here.")
        }
        if losses.contains(.song) { parts.append("The sound you added can't be found any more.") }
        if losses.contains(.unknownEdit) {
            parts.append("Some edits were made with another version of the app and were left out.")
        }
        return parts.isEmpty ? nil : parts.joined(separator: "\n\n")
    }
}
