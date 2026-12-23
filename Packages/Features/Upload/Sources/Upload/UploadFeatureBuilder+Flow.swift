import CoreModels
import CoreStorage
import MediaPlayback
import UIKit

// The screens of one flow, in the order they are walked: the camera or the
// library, the editor, the finalisation screen. Each writes what its author
// decides on the flow's `PostDraft`, which is kept on disk as it changes.
extension UploadFeatureBuilder {
    /// A new post's flow. A post an earlier session left unfinished joins the
    /// drafts now (`MediaDraftStore.begin`).
    func makeFlow(library: any MediaLibraryRecalling) -> MediaPostFlow {
        MediaPostFlow(library: library, work: drafts.media.begin(), places: placeChoosers)
    }

    /// The stack that carries `flow`, full screen.
    func makeNavigation(_ screens: [UIViewController], for flow: MediaPostFlow) -> UploadNavigationController {
        // ⚠️ NOT A PLAIN `UINavigationController`: UIKit's full-width back-swipe
        // would let a drag anywhere on the screen leave the flow, and this one is
        // wanted from the window's edge only. See `UploadNavigationController`.
        let navigation = UploadNavigationController(rootViewController: screens[0])
        if screens.count > 1 { navigation.setViewControllers(screens, animated: false) }
        navigation.carry(flow.keeper)
        // ⚠️ FULL SCREEN (#1904, the owner 2026-10-30): a multistep photo and
        // video edit, and a camera view — the HIG's own cases for it. The sheet
        // drew a card over the media, put the editor's sound picker and stickers
        // in a sheet over a sheet, and let a drag on its grabber drop up to 20
        // picked items unasked. UIKit's rise from the bottom; Cancel and the ✕
        // are the ways out, and ask before they drop anything.
        navigation.modalPresentationStyle = .fullScreen
        return navigation
    }

    /// The library, with the flow's selection already ticked.
    ///
    /// `isRoot` false: pushed over the camera, whose chevron is the way back.
    /// The "Cancel" the picker states for itself would close the whole camera
    /// from a screen the author reached by one tap from it.
    func makePicker(for flow: MediaPostFlow, isRoot: Bool) -> MediaPickerViewController {
        let draft = flow.draft, keeper = flow.keeper
        let picker = MediaPickerViewController(library: flow.library) { [self] chosen in
            draft.items = chosen
            // What was edited comes back as it was left, but for the sound,
            // which is the whole post's (#3113): what was added since takes it.
            draft.adopt(PostSoundtrack.settled(draft.edits, for: chosen, opening: draft.presetSound), for: chosen)
            return makeEditor(for: flow)
        }
        if !flow.holdsCaptures { picker.restore(draft.items) }
        picker.onSelectionChange = { draft.items = $0 }
        picker.onCancel = { keeper.leave() }
        picker.onOpenDrafts = { [self, weak picker] in
            picker?.navigationController?.pushViewController(makeDraftsList(for: flow), animated: true)
        }
        picker.followDraftCount(of: drafts)
        if !isRoot { picker.navigationItem.leftBarButtonItems = nil }
        return picker
    }

    func makeCamera(for flow: MediaPostFlow) -> CaptureViewController {
        let draft = flow.draft, keeper = flow.keeper
        let camera = CaptureViewController(
            source: makeCaptureSource(),
            folder: draft.captureFolder,
            captures: flow.captures,
            libraryFace: { await Self.libraryFace(of: flow.library) },
            makeLibraryPicker: { [self] in makePicker(for: flow, isRoot: false) }
        ) { [self] items, initialEdits in
            draft.items = items
            // The sound the camera was opened with is the post's; the author
            // can still change or remove it in the editor.
            draft.adopt(PostSoundtrack.laying(draft.presetSound, on: items, over: initialEdits), for: items)
            return makeEditor(for: flow)
        }
        camera.soundtrack = draft.presetSound.map { song in
            let filming = CaptureSoundtrack(song: song)
            // Where it starts goes with the clips filmed to it, a draft's too.
            filming.onStartChange = { draft.presetSound?.startSeconds = $0 }
            return filming
        }
        if !draft.take.clips.isEmpty { camera.restore(draft.take) }
        camera.onTakeChange = { draft.take = $0 }
        camera.onClose = { keeper.leave() }
        return camera
    }

    /// The editor over what was chosen, as it was last left.
    func makeEditor(for flow: MediaPostFlow) -> MediaEditorViewController {
        let draft = flow.draft, keeper = flow.keeper
        let items = draft.items
        let editor = MediaEditorViewController(
            items: items, library: flow.library(for: items),
            // ⚠️ THE DRAFT'S BAG, so an imported song outlives the editor until
            // the post is out — see `PostDraft.soundtrackFiles`.
            soundtracks: SystemSoundtrackSource(files: draft.soundtrackFiles),
            initialEdits: draft.edits
        ) { [self] _, edits in
            draft.adopt(edits, for: items)
            return makeFinalisation(for: flow)
        }
        editor.onEditsChange = { draft.adopt($0, for: items) }
        editor.onSaveDraft = { keeper.saveDraft() }
        // ⚠️ THE SCREENS THAT READ A CAPTURE HOLD ITS FILE — "Post" keeps
        // reading after the author steps back to the camera. See
        // `CapturedMediaLibrary.hold(_:by:)`.
        flow.captures.hold(items, by: editor)
        return editor
    }

    /// ⚠️ THE SCREEN DISMISSES ITSELF, and a published post is broadcast on
    /// `ComposedPostChannel`: all there is to do here is let go of its draft.
    /// The keeper is held by this screen, so a post that lands, or fails, once
    /// the flow has closed still finds its copy.
    func makeFinalisation(for flow: MediaPostFlow) -> NewPostViewController {
        let draft = flow.draft, keeper = flow.keeper
        let items = draft.items
        let screen = NewPostViewController(
            items: items, edits: draft.edits, library: flow.library(for: items), composer: composer, draft: draft
        ) { _ in keeper.published() }
        flow.captures.hold(items, by: screen)
        return screen
    }
}

/// Keeps "Drafts (3)" true while the picker is up.
@MainActor
final class DraftCountObservation {
    private let text = NotificationTokens()
    private var media: StoreObservation?

    init(_ store: PostDraftStore, onChange: @escaping @MainActor (Int) -> Void) {
        let tell: @MainActor @Sendable () -> Void = { [weak store] in
            guard let store else { return }
            onChange(store.count)
        }
        text.replace(with: [
            NotificationCenter.default.addObserver(
                forName: PostDraftStore.didChangeNotification, object: store, queue: .main
            ) { _ in MainActor.assumeIsolated { tell() } },
        ])
        media = store.media.changes.observeOnMain { tell() }
        tell()
    }
}

extension MediaPickerViewController {
    func followDraftCount(of store: PostDraftStore) {
        draftCountObservation = DraftCountObservation(store) { [weak self] count in self?.draftCount = count }
    }
}
