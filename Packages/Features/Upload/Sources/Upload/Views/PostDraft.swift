import CoreModels
import CoreStorage
import Foundation
import MediaPlayback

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
    var presetSound: VideoSoundtrack?

    var title = "" { didSet { keeper?.draftChanged() } }
    var caption = "" { didSet { keeper?.draftChanged() } }
    var settings = NewPostViewController.Settings() { didSet { keeper?.draftChanged() } }

    /// ⚠️ **`nil` MEANS "THE AUTHOR NEVER CHOSE", NOT "NO COVER".** The screen's
    /// initialiser picks the first photo as a default, so a draft that stored
    /// that default could not be told apart from a real choice — and restoring it
    /// would be indistinguishable either way. Only an explicit pick is recorded,
    /// and the screen falls back to its own default when this is empty.
    var coverID: String? { didSet { keeper?.draftChanged() } }

    /// The post is on its way: closing the flow is not leaving work behind.
    var isPublishing = false

    /// The keys its publish goes out under, kept with it.
    let keys = PublishKeyring()

    /// Writes this post down as it is made. Weak: it holds the post.
    weak var keeper: (any PostDraftKeeping)?

    /// Where the author wants the post on the map (#3100): the place they
    /// picked, if any, and how precisely others see it. A neighbourhood,
    /// anywhere known, until they say otherwise.
    var placeChoice = PostPlaceChoice() { didSet { keeper?.draftChanged() } }

    /// The place of an author who picked none, kept for every retry: after a
    /// relaunch too, with the keys it is part of (`PublishKeyring.places`).
    private let places: PostPlaceKeeper

    /// What a post of `items`, in their order, is published with: the
    /// author's choice, its place filled in from the pictures or the device
    /// when they picked none.
    func place(for items: [MediaLibraryItem], in library: any MediaLibraryReading) -> PostPlaceChoice {
        places.kept = keys.places
        defer { keys.places = places.kept }
        return places.resolved(placeChoice, items: items, in: library)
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

    /// - Parameter placeSuggestions: nil places only what the author placed.
    init(placeSuggestions: PostPlaceSuggestions? = nil) {
        places = PostPlaceKeeper(placeSuggestions)
    }

    /// Takes what the editor has decided about `items`. Another item's edits
    /// stay: chosen again, it comes back as it was left.
    func adopt(_ decided: [String: MediaEdits], for items: [MediaLibraryItem]) {
        var next = edits
        for item in items { next[item.id] = decided[item.id] }
        if next != edits { edits = next }
    }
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
    /// The publish failed once the flow had closed. Whether the post is kept
    /// in the drafts, to be found there.
    func publishFailedAfterClosing() -> Bool
}
