import CoreModels
import CoreStorage
import FeedInterface
import LaunchArguments
import MapsInterface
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
    let composer: any PostComposing
    /// A closure rather than a value: the composition root builds the feed
    /// builder lazily, and the feed builder reaches the router, which reaches
    /// back here.
    let textPostScreens: () -> any TextPostScreenBuilding
    /// The made-up library's clips; nil outside the mock. Internal: the send
    /// picker's library (`UploadFeatureBuilder+Send`) reads it too.
    let fakeLibraryClips: FakeLibraryClips?
    /// The "On the map" row of every post made here (#3102), the map's own.
    let placeChoosers: any PostPlaceChooserBuilding
    /// The viewer's drafts of every kind: the app's one store (#3106).
    let drafts: PostDraftStore

    public init(
        composer: any PostComposing,
        textPostScreens: @escaping () -> any TextPostScreenBuilding,
        fakeLibraryClips: FakeLibraryClips?,
        placeChoosers: any PostPlaceChooserBuilding,
        drafts: PostDraftStore
    ) {
        self.placeChoosers = placeChoosers
        self.composer = composer
        self.textPostScreens = textPostScreens
        self.fakeLibraryClips = fakeLibraryClips
        self.drafts = drafts
    }

    /// "Upload Media" — photos and videos from the library.
    ///
    /// Full screen (#1904), showing the album as a three-column grid.
    public func makeMediaUploadViewController() -> UIViewController {
        // Exports and flattened clips a process that died mid-flow left in
        // `tmp/UploadMedia` (#898); files a live flow holds are spared.
        UploadMediaFile.sweepOrphans()
        let flow = makeFlow(library: makeLibrary())
        return makeNavigation([makePicker(for: flow, isRoot: true)], for: flow)
    }

    /// "Camera" — a photograph or a video, captured here.
    ///
    /// Full screen like the picker (#1904), opening on the camera; a capture
    /// goes on to the editor and the finalisation screen exactly as a library
    /// pick does.
    ///
    /// ⚠️ **THE DRAFT OWNS THE CAPTURES' FILES.** `PostDraft.captureFolder` is
    /// removed when the draft goes, which is when this sheet does — after the
    /// post is out, never under the export reading it. A stored copy has files
    /// of its own (`DraftKeeper`).
    ///
    /// - Parameter soundtrack: a sound chosen before the camera opened — "Use
    ///   this sound" on a post (#3113). Named at the top of the camera, heard
    ///   while a clip is filmed (`CaptureSoundtrack`), and the sound of the post
    ///   made from here, a capture's or the library's, in the editor it lands
    ///   on; the author can still change or remove it there.
    public func makeCameraViewController(soundtrack: VideoSoundtrack? = nil) -> UIViewController {
        let flow = makeFlow(library: makeLibrary())
        // Captures left by a process that died with a camera sheet up — this
        // draft's own folder is already registered, so it is spared.
        CaptureFolder.sweepOrphans()
        UploadMediaFile.sweepOrphans()
        flow.draft.presetSound = soundtrack
        return makeNavigation([makeCamera(for: flow)], for: flow)
    }

    /// The face of the camera's library shortcut: the newest picture, fetched
    /// alone and off the main actor for the device's library
    /// (`CaptureLibraryFace`); asked of the stand-in library, which is
    /// synthetic and cheap, in a DEBUG build handed one.
    static func libraryFace(of library: any MediaLibraryReading) async -> UIImage? {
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

    /// "Text Post" — a post with no media, written on its own page.
    public func makeTextPostViewController() -> UIViewController {
        makeTextPostScreen(attaching: nil, openingDraft: nil)
    }

    /// "Share as a Post" on a channel (#2216): the same Text Post screen,
    /// opened with the channel's card attached, publishing through the same
    /// pipeline — the card and an optional place ride the create request.
    public func makeShowcaseComposer(attaching embed: PostEmbed) -> UIViewController {
        makeTextPostScreen(attaching: embed, openingDraft: nil)
    }

    /// The real library, unless a DEBUG build was asked for a made-up one.
    ///
    /// `-upload-fake-library <count>` stands in a synthetic library, for the
    /// reason `-mock-compose-demo` draws its own gradient: a simulator's own
    /// library is six stock images deep, which is too few to photograph a
    /// numbered selection or a tray that scrolls.
    func makeLibrary() -> any MediaLibraryRecalling {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let count = LaunchArgument.uploadFakeLibrary.intValue(in: arguments), let fakeLibraryClips {
            return DebugMediaLibrary(count: count, clips: fakeLibraryClips)
        }
        #endif
        return PhotosMediaLibrary()
    }
}
