import CoreModels
import FeedInterface
import LaunchArguments
import MediaPlayback
import UIKit
import UploadInterface

/// The clips of the made-up library (`-upload-fake-library`, DEBUG): a video
/// source for clips `seconds` long, which turns a `mock://video/…` URL into
/// real H.264 bytes and a `-rich-media` encode into a local file. The mock
/// composition hands MediaPlaybackFixtures' `PlaceholderVideoFetcher`
/// (#2516); production has none, and the flag then opens the device's own
/// library.
public typealias FakeLibraryClips = @Sendable (_ seconds: Double) -> any VideoSource

/// The screens behind the tab bar's "+" menu that belong to this package:
/// Camera, Upload Media and Text Post.
///
/// CAMERA IS THIS PACKAGE'S OWN SCREEN TOO, because its output IS an upload:
/// `CaptureViewController` photographs and records, and hands what it caught to
/// the same editor and the same finalisation screen the library's picks go to
/// — see `makeCameraViewController()`.
///
/// TEXT POST IS DRAWN BY FEED. It is a text post's own page, born empty — the
/// same header, stream, composer and footer — and the first message the viewer
/// sends is published as the post, which the page then becomes. Upload supplies
/// the part it owns: `PostComposer`, behind Feed's `TextPostPublishing`.
///
/// UPLOAD MEDIA IS THIS PACKAGE'S OWN SCREEN. It opens on the device library
/// (`MediaPickerViewController`), goes on to the editor
/// (`MediaEditorViewController`), which shows what was chosen full-bleed in the
/// order it was chosen and can lay each one filled or whole, dress it in a look
/// and cut or straighten it, and ends at
/// `NewPostViewController` — the cover, a title, a caption and the post's
/// settings — which publishes through `PostComposer`.
///
/// ⚠️ **THAT LAST SCREEN DRAWS MORE THAN THE CONTRACT CARRIES, ON PURPOSE.**
/// Of what it offers, only the media, their ORDER (the cover), the caption and
/// the post's place on the map reach the server; the title and the six settings are honoured by the screen
/// alone and say so on it (`dev/BACKEND_GAPS.md` §21, §22). Read that screen's
/// own comment before wiring anything there to a field that does not exist.
@MainActor
public struct UploadFeatureBuilder: UploadFeatureBuilding {
    private let composer: any PostComposing
    /// A closure rather than a value: the composition root builds the feed
    /// builder lazily, and the feed builder reaches the router, which reaches
    /// back here.
    private let textPostScreens: () -> any TextPostScreenBuilding
    /// The made-up library's clips; nil outside the mock. Internal: the send
    /// picker's library (`UploadFeatureBuilder+Send`) reads it too.
    let fakeLibraryClips: FakeLibraryClips?
    /// Where a post stands when its author picked no place (#3100); nil in a
    /// build whose screens don't show it yet.
    private let placeSuggestions: PostPlaceSuggestions?

    public init(
        composer: any PostComposing,
        textPostScreens: @escaping () -> any TextPostScreenBuilding,
        fakeLibraryClips: FakeLibraryClips?,
        placeSuggestions: PostPlaceSuggestions?
    ) {
        self.placeSuggestions = placeSuggestions
        self.composer = composer
        self.textPostScreens = textPostScreens
        self.fakeLibraryClips = fakeLibraryClips
    }

    /// "Upload Media" — photos and videos from the library.
    ///
    /// Full screen (#1904), showing the album as a three-column grid.
    public func makeMediaUploadViewController() -> UIViewController {
        // ⚠️ ONE LIBRARY FOR THE WHOLE FLOW, NOT ONE PER SCREEN. The Photos
        // implementation keeps the assets it fetched keyed by identifier, and
        // every thumbnail request looks its asset up in there — so an editor
        // handed a library of its own would be asking for pictures that library
        // has never fetched, and would draw nothing at all.
        let library = makeLibrary()
        // Exports and flattened clips a process that died mid-flow left in
        // `tmp/UploadMedia` (#898); files a live flow holds are spared.
        UploadMediaFile.sweepOrphans()
        // ⚠️ **ONE DRAFT PER PRESENTATION, AND IT MUST BE BORN HERE.** The
        // finalisation screen is rebuilt on every "Next" — the closure below
        // constructs a fresh `NewPostViewController` each time — so a caption
        // typed before stepping back to the editor had nowhere to survive.
        //
        // Declared OUTSIDE both closures on purpose: inside, it would be made
        // again on every call and would reproduce the very bug it fixes while
        // looking exactly like the fix. It lives as long as this sheet and dies
        // with it — session-scoped, nothing on disk, nothing global.
        let draft = PostDraft(placeSuggestions: placeSuggestions)
        let picker = makePicker(library: library, draft: draft)
        // ⚠️ NOT A PLAIN `UINavigationController`: UIKit's full-width back-swipe
        // would let a drag anywhere on the screen leave the flow, and this one is
        // wanted from the window's edge only. See `UploadNavigationController`.
        let navigation = UploadNavigationController(rootViewController: picker)
        // ⚠️ FULL SCREEN (#1904, the owner 2026-10-30): a multistep photo and
        // video edit — the HIG's own case for it. The sheet drew a card over
        // the media, put the editor's sound picker and stickers in a sheet
        // over a sheet, and let a drag on its grabber drop up to 20 picked
        // items unasked. UIKit's rise from the bottom; Cancel is the way out,
        // and asks before it drops a selection.
        navigation.modalPresentationStyle = .fullScreen
        return navigation
    }

    /// "Camera" — a photograph or a video, captured here.
    ///
    /// Full screen like the picker (#1904), opening on the camera; a capture
    /// goes on to the editor and the finalisation screen exactly as a library
    /// pick does.
    ///
    /// ⚠️ **THE DRAFT OWNS THE CAPTURES' FILES.** `PostDraft.captureFolder` is
    /// removed when the draft goes, which is when this sheet does — after the
    /// post is out, never under the export reading it.
    ///
    /// ⚠️ **TWO LIBRARIES, EACH FOR ITS OWN SCREENS.** The editor and the
    /// finalisation screen of a CAPTURE read `CapturedMediaLibrary`, which
    /// serves the files in the draft's folder; the library shortcut beside the
    /// shutter opens the ordinary picker, whose editor reads the device's
    /// library as it always has. Handing either the other's library would ask
    /// it for items it never registered.
    ///
    /// - Parameter soundtrack: a sound chosen before the camera opened — "Use
    ///   this sound" on a post. Named at the top of the camera, and laid under
    ///   every clip the author takes, in the editor they land on; they can
    ///   still change or remove it there.
    public func makeCameraViewController(soundtrack: VideoSoundtrack? = nil) -> UIViewController {
        let draft = PostDraft(placeSuggestions: placeSuggestions)
        // Captures left by a process that died with a camera sheet up — this
        // draft's own folder is already registered, so it is spared.
        CaptureFolder.sweepOrphans()
        UploadMediaFile.sweepOrphans()
        let captures = CapturedMediaLibrary(places: placeSuggestions)
        let recents = makeLibrary()
        let composer = self.composer
        let camera = CaptureViewController(
            source: makeCaptureSource(),
            folder: draft.captureFolder,
            captures: captures,
            libraryFace: { await Self.libraryFace(of: recents) },
            makeLibraryPicker: { [self] in
                let picker = makePicker(library: recents, draft: draft)
                // ⚠️ PUSHED, SO ITS WAY OUT IS THE CHEVRON BACK TO THE CAMERA.
                // The picker states "Cancel" for the sheet it is usually the
                // root of; kept here, it would close the whole camera from a
                // screen the author reached by one tap from it.
                picker.navigationItem.leftBarButtonItems = nil
                return picker
            }
        ) { items, initialEdits in
            var initialEdits = initialEdits
            if let soundtrack {
                for item in items where item.isVideo {
                    var edits = initialEdits[item.id] ?? .untouched
                    edits.soundtrack = soundtrack
                    initialEdits[item.id] = edits
                }
            }
            let editor = MediaEditorViewController(
                items: items, library: captures,
                soundtracks: SystemSoundtrackSource(files: draft.soundtrackFiles),
                initialEdits: initialEdits
            ) { editing, edits in
                let finalisation = NewPostViewController(
                    items: editing, edits: edits,
                    library: captures, composer: composer, draft: draft
                ) { _ in }
                // ⚠️ THE SCREENS THAT READ A CAPTURE HOLD ITS FILE — "Post"
                // keeps reading after the author steps back to the camera.
                // See `CapturedMediaLibrary.hold(_:by:)`.
                captures.hold(editing, by: finalisation)
                return finalisation
            }
            captures.hold(items, by: editor)
            return editor
        }
        camera.presetSoundTitle = soundtrack?.title
        let navigation = UploadNavigationController(rootViewController: camera)
        // ⚠️ FULL SCREEN (#1904): a camera view, by the HIG's own example —
        // the preview edge to edge, no grabber over it, no sheet's pull
        // competing with the capture's drags. The ✕ is the way out, and asks
        // before it discards takes.
        navigation.modalPresentationStyle = .fullScreen
        return navigation
    }

    /// The face of the camera's library shortcut: the newest picture, fetched
    /// alone and off the main actor for the device's library
    /// (`CaptureLibraryFace`); asked of the stand-in library, which is
    /// synthetic and cheap, in a DEBUG build handed one.
    private static func libraryFace(of library: any MediaLibraryReading) async -> UIImage? {
        #if DEBUG
        if library is DebugMediaLibrary {
            guard let first = await library.albums().first,
                  let newest = await library.items(in: first.id).first else { return nil }
            return await library.thumbnail(for: newest.id, size: CGSize(width: 44, height: 44))
        }
        #endif
        let side = 44 * UITraitCollection.current.displayScale
        return await CaptureLibraryFace.newestPicture(pixels: CGSize(width: side, height: side))?.image
    }

    /// The library picker and the editor → finalisation chain behind it, for
    /// `library` and `draft`.
    ///
    /// ⚠️ **THE DRAFT'S BAG, so an imported song outlives the editor until the
    /// post is out — see `PostDraft.soundtrackFiles`.**
    private func makePicker(library: any MediaLibraryReading, draft: PostDraft) -> MediaPickerViewController {
        let composer = self.composer
        return MediaPickerViewController(library: library) { chosen in
            MediaEditorViewController(
                items: chosen, library: library,
                soundtracks: SystemSoundtrackSource(files: draft.soundtrackFiles)
            ) { editing, edits in
                // ⚠️ THE SCREEN DISMISSES ITSELF. This closure cannot reach the
                // navigation controller — it is built after the picker that
                // owns this one — and a published post is broadcast on
                // `ComposedPostChannel`, so the feed already has it and nobody
                // here needs telling.
                NewPostViewController(
                    items: editing, edits: edits,
                    library: library, composer: composer, draft: draft
                ) { _ in }
            }
        }
    }

    /// "Text Post" — a post with no media, written on its own page.
    public func makeTextPostViewController() -> UIViewController {
        textPostScreens().makeTextPostScreen(publisher: makeTextPostPublisher())
    }

    /// "Share as a Post" on a channel (#2216): the same Text Post screen,
    /// opened with the channel's card attached, publishing through the same
    /// pipeline — the card and an optional place ride the create request.
    public func makeShowcaseComposer(attaching embed: PostEmbed) -> UIViewController {
        textPostScreens().makeTextPostScreen(
            publisher: makeTextPostPublisher(), attaching: embed
        )
    }

    /// One per screen: its retries share a key and a place.
    private func makeTextPostPublisher() -> ComposerTextPostPublisher {
        ComposerTextPostPublisher(composer: composer, places: PostPlaceKeeper(placeSuggestions))
    }

    private static func pendingMessage(for chosen: [MediaLibraryItem]) -> String {
        let videos = chosen.filter(\.isVideo).count
        let photos = chosen.count - videos
        var parts: [String] = []
        if photos > 0 {
            parts.append(photos == 1 ? "1 photo" : "\(photos) photos")
        }
        if videos > 0 {
            parts.append(videos == 1 ? "1 video" : "\(videos) videos")
        }
        let what = parts.joined(separator: " and ")
        return "\(what), in the order you chose. Writing the caption and publishing comes next."
    }

    /// The real library, unless a DEBUG build was asked for a made-up one.
    ///
    /// `-upload-fake-library <count>` stands in a synthetic library, for the
    /// reason `-mock-compose-demo` draws its own gradient: a simulator's own
    /// library is six stock images deep, which is too few to photograph a
    /// numbered selection or a tray that scrolls.
    private func makeLibrary() -> any MediaLibraryReading {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let count = LaunchArgument.uploadFakeLibrary.intValue(in: arguments), let fakeLibraryClips {
            return DebugMediaLibrary(count: count, clips: fakeLibraryClips)
        }
        #endif
        return PhotosMediaLibrary()
    }
}
