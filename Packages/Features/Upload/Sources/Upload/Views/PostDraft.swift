import CoreModels
import CoreStorage
import Foundation
import MapsInterface
import MediaPlayback
import UIKit

/// The post being made, as the flow's screens know it: what was chosen, what
/// was done to it, and what was written about it.
///
/// ⚠️ **THE FINALISATION SCREEN IS REBUILT EVERY TIME "NEXT" IS PRESSED**, and
/// so is the editor. What the author decided on either is written here at the
/// same moment as on the screen, so stepping back and forward again finds it.
///
/// ⚠️ **ONE PER FLOW, MADE WHERE THE FLOW'S CLOSURES ARE BUILT.** Inside a
/// closure it would be made again at every "Next".
///
/// ⚠️ **EVERY WRITE REACHES THE DISK (#3106).** `keeper` hears each change and
/// writes the safety copy: a crash offers the post back, and "Save draft" is
/// the same copy given a place in the list. `StoredPost` is its shape there.
@MainActor
final class PostDraft {
    /// What was chosen, in the order it was chosen.
    var items: [MediaLibraryItem] = [] { didSet { keeper?.draftChanged() } }
    /// What the editor did to each of them; absent means untouched.
    private(set) var edits: [String: MediaEdits] = [:] { didSet { keeper?.draftChanged() } }
    /// The clips the camera holds, and what they are handed over wearing.
    var take = DraftTake() { didSet { keeper?.draftChanged() } }
    /// The sound the camera was opened with ("Use this sound").
    var presetSound: VideoSoundtrack? { didSet { keeper?.draftChanged() } }

    var title = "" { didSet { keeper?.draftChanged() } }
    var caption = "" { didSet { keeper?.draftChanged() } }
    var settings = NewPostViewController.Settings() { didSet { keeper?.draftChanged() } }

    /// ⚠️ **`nil` MEANS "THE AUTHOR NEVER CHOSE", NOT "NO COVER".** The screen's
    /// initialiser picks the first photo as a default, so a draft that stored
    /// that default could not be told apart from a real choice — and restoring it
    /// would be indistinguishable either way. Only an explicit pick is recorded,
    /// and the screen falls back to its own default when this is empty.
    var coverID: String? { didSet { keeper?.draftChanged() } }

    /// What is published, in order: the cover first, then the rest as chosen.
    var publishOrder: [MediaLibraryItem] {
        guard let cover = items.first(where: { $0.id == coverID }) else { return items }
        return [cover] + items.filter { $0.id != cover.id }
    }

    /// The recording a voice post starts with, and the profile a text or voice
    /// post is by when it is not the active one (#3107): these have no flow,
    /// only a publish (`PostOutbox`).
    var voice: TextPostVoice?
    var authorID: String?

    /// The keys its publish goes out under, kept with it.
    let keys = PublishKeyring()

    /// The files its publish sends, as the post is now.
    var uploads: [PublishKeyring.Item] {
        guard let voice, items.isEmpty else {
            let order = publishOrder
            return order.map { item in
                let edits = self.edits[item.id] ?? .untouched
                return .init(
                    id: item.id, edits: edits, holdsSound: item.isVideo && order.count == 1 && edits.soundtrack != nil
                )
            }
        }
        return [.init(id: voice.uploadID)]
    }

    /// Writes this post down as it is made. Weak: it holds the post.
    weak var keeper: (any PostDraftKeeping)?

    /// Where the post stands on the map, as the publish screen's row says it
    /// (#3102). Nil until that screen is reached: the author's own default.
    ///
    /// ⚠️ THE PLACE IS KEPT, GIVEN BY THE PHONE OR NOT: the post is from where
    /// it was made, and a retry from elsewhere is the same post (#3106).
    var placeChoice: PostPlaceChoice? { didSet { keeper?.draftChanged() } }

    /// Makes the "On the map" row; nil on a flow that posts nothing.
    private let placeChoosers: (any PostPlaceChooserBuilding)?

    /// The row for a post of `items`, in their order as they are now,
    /// starting where the author left it.
    func makePlaceChooser(
        for items: @escaping () -> [MediaLibraryItem], in library: any MediaLibraryReading
    ) -> (any PostPlaceChoosing)? {
        let subject = PostPlaceSubject(
            picture: {
                guard let first = items().first else { return nil }
                return await library.thumbnail(for: first.id, size: CGSize(width: 240, height: 240))
            },
            mediaPlace: { items().lazy.compactMap { library.place(for: $0.id) }.first }
        )
        guard let chooser = placeChoosers?.makeChooser(for: subject, startingAt: placeChoice) else { return nil }
        chooser.onChange = { [weak self] in self?.placeChoice = $0 }
        // A draft opened and left alone has not changed.
        if placeChoice != chooser.choice { placeChoice = chooser.choice }
        return chooser
    }

    /// The songs the editor imported for this post — the files themselves.
    ///
    /// ⚠️ **HERE, AND NOT IN THE EDITOR, SO THEY OUTLIVE PUBLISHING.** The
    /// export reads a song while "Post" is working, and the sheet — with this
    /// draft — is dismissed only once the post is out. The files are deleted
    /// when the draft goes; a stored copy has its own.
    let soundtrackFiles = TempFileBag()

    /// What the camera captured for this post — photographs, clips and the
    /// video a take is stitched into.
    ///
    /// ⚠️ **HERE FOR `soundtrackFiles`' REASON.** The editor and the
    /// finalisation screen both read these files, and publishing reads them
    /// last; the folder is removed when the draft goes, which is when the sheet
    /// does. See `CaptureFolder`.
    let captureFolder = CaptureFolder()

    init(placeChoosers: (any PostPlaceChooserBuilding)? = nil) {
        self.placeChoosers = placeChoosers
    }

    /// Takes what the editor has decided about `items`. Another item's edits
    /// stay: chosen again, it comes back as it was left.
    func adopt(_ decided: [String: MediaEdits], for items: [MediaLibraryItem]) {
        var next = edits
        for item in items { next[item.id] = decided[item.id] }
        if next != edits { edits = next }
    }
}

extension TextPostVoice {
    /// What its upload is known by: its file's name, the same in a stored copy.
    var uploadID: String { fileURL.lastPathComponent }
}

/// A take in progress: its clips, and the look and the shape they are handed to
/// the editor with.
struct DraftTake: Equatable, Sendable {
    var clips: [CaptureClip] = []
    var ratio: CaptureRatio = .tall
    var filter: MediaFilter = .original
}

/// Who writes a post down while it is made (`DraftKeeper`).
@MainActor
protocol PostDraftKeeping: AnyObject {
    /// Something about the post changed.
    func draftChanged()
    /// "Save draft": the post joins the drafts, and the flow closes.
    func saveDraft()
    /// Waits until the post, and its keys, are on disk as they are now.
    func flush() async
}
