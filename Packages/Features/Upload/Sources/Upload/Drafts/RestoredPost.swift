import CoreModels
import CoreStorage
import MapsInterface
import UIKit

/// A stored post read back: what was chosen and decided, and the captures it
/// owns, ready for the flow's screens (`MediaPostFlow.restore`) or to be
/// published with no screen at all (`PostOutbox`, #3107).
@MainActor
struct RestoredPost {
    let draft: PostDraft
    let captures: CapturedMediaLibrary
    /// The screen its author was on.
    let step: StoredPost.Step
    /// How many of its items could not be found any more.
    let missingCount: Int
    /// What the author is told when it did not come back whole.
    let notice: String?

    /// The library that serves its items (`MediaPostFlow.library(for:)`).
    func source(_ library: any MediaLibraryReading) -> any MediaLibraryReading {
        draft.items.contains { captures.url(for: $0.id) != nil } ? captures : library
    }

    /// `places`: what the flow's "On the map" row is made with. ⚠️ NIL WITH NO
    /// SCREEN: a post is sent with the place and the level it was handed over
    /// with, and nothing reads where the phone is by then (#3104, #3107).
    static func read(
        _ folder: MediaDraftFolder, library: any MediaLibraryRecalling, places: (any PostPlaceChooserBuilding)?
    ) async throws -> RestoredPost {
        guard let data = try? folder.content() else { throw DraftOpenError.gone }
        let stored = try StoredPost.read(data)
        let found = try await recall(stored.items ?? [], from: library)

        let draft = PostDraft(placeChoosers: places)
        let captures = CapturedMediaLibrary(devicePlace: { places?.devicePlace })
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
        draft.authorID = stored.author
        if let voice = stored.voice {
            let url = folder.file(named: voice.file)
            if FileManager.default.fileExists(atPath: url.path) {
                draft.voice = TextPostVoice(fileURL: url, duration: voice.seconds, waveform: voice.waveform)
            } else {
                losses.insert(.voice)
            }
        }
        if let keys = folder.publishKeys() { draft.keys.restore(keys) }

        return RestoredPost(
            draft: draft, captures: captures,
            step: stored.step.flatMap(StoredPost.Step.init(rawValue:)) ?? .selection,
            missingCount: missing,
            notice: notice(missing: missing, nothingLeft: items.isEmpty, losses: losses)
        )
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
        if losses.contains(.voice) { parts.append("Your recording can't be found any more.") }
        if losses.contains(.unknownEdit) {
            parts.append("Some edits were made with another version of the app and were left out.")
        }
        return parts.isEmpty ? nil : parts.joined(separator: "\n\n")
    }
}
