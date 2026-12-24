import CoreLocation
import CoreModels
import MediaCore
import MediaCoreFixtures
import Testing
import TestSupport
import UIKit
@testable import Maps

/// A picture that lands after the store stopped watching its marker
/// (`MapboxMarkerStore.watchSeconds`) is drawn when it lands (#3149): on a
/// slow network a cover took longer than the watch, and its marker stayed
/// bare until something else configured it.
///
/// The watch ends before any picture can land: it is stepped past in the same
/// turn as the marker arrives, and a load answers in a later one.
@MainActor
@Suite(.serialized)
final class MapLatePictureTests {
    private static let home = CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522)
    private let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("late-pictures-\(UUID().uuidString)", isDirectory: true)

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    private func pin(
        _ kind: MapPin.Kind, cover: String? = nil, avatar: String? = nil, icon: String? = nil, sheet: String? = nil
    ) -> MapPin {
        MapPin(
            postID: PostID("late"), latitude: Self.home.latitude, longitude: Self.home.longitude,
            thumbnailURL: cover.flatMap(URL.init(string:)), kind: kind, authorAvatarURL: avatar.flatMap(URL.init(string:)),
            animatedIconID: icon, previewSheetID: sheet
        )
    }

    /// The rig with `pin` on it, its picture's watch over and its loop
    /// stopped, its pictures still on their way.
    private func waiting(
        _ pin: MapPin, pipeline: ImagePipeline = ImagePipeline(fetcher: PlaceholderImageFetcher()),
        icons: (any AnimatedIconProviding)? = nil, previews: AnimatedIconCatalog? = nil
    ) throws -> (rig: MapLoadRig, entry: MapboxMarkerStore.Entry) {
        let rig = try MapLoadRig(
            posts: [pin], centre: Self.home, zoom: 13, imagePipeline: pipeline, iconCatalog: icons, previewCatalog: previews
        )
        rig.look(at: Self.home, zoom: 13)
        stepPastTheWatch(rig)
        #expect(!isLooping(rig), "the loop runs on while the map waits")
        return (rig, try #require(rig.id(pin.postID).flatMap(rig.store.entry)))
    }

    /// Enough of the loop's steps for a look at every marker and its draw,
    /// all of them after the watch.
    private func stepPastTheWatch(_ rig: MapLoadRig) {
        for _ in 0..<8 { rig.store.step(at: CACurrentMediaTime() + MapboxMarkerStore.watchSeconds * 2) }
    }

    private func isLooping(_ rig: MapLoadRig) -> Bool { rig.store.heldCounts["markers.link"] == 1 }

    private func cover(_ rig: MapLoadRig, _ id: String) -> (cover: CGImage, preview: CGImage?)? {
        guard case .cover(let cover, let preview)? = rig.scene.pictures[id]?.content else { return nil }
        return (cover, preview)
    }

    @Test func aCoverThatLandsAfterTheWatchIsDrawn() async throws {
        let (rig, entry) = try waiting(pin(.photo, cover: "mock://late/cover"))
        #expect(rig.store.drawnCount == 0, "a marker with no picture is on the map")
        #expect(await settle { entry.view.card.imageView.image != nil }, "the cover never landed")
        #expect(isLooping(rig) || rig.store.drawnCount == 1, "the landing asked for no look")
        stepPastTheWatch(rig)
        #expect(rig.store.drawnCount == 1, "the cover landed and its marker stayed bare")
        #expect(cover(rig, entry.id) != nil)
        #expect(!isLooping(rig), "the loop runs on once the cover is drawn")
    }

    /// A marker already on the map with its cover takes the sheet that lands
    /// late.
    @Test func aPreviewSheetThatLandsOnADressedMarkerIsDrawn() async throws {
        let pipeline = ImagePipeline(fetcher: PlaceholderImageFetcher())
        pipeline.store(solid(), for: try #require(URL(string: "mock://late/warm")), size: .full)
        let (rig, entry) = try waiting(
            pin(.video, cover: "mock://late/warm", sheet: "wave"), pipeline: pipeline, previews: try previews()
        )
        #expect(rig.store.drawnCount == 1)
        #expect(cover(rig, entry.id)?.preview == nil)
        #expect(await settle { entry.view.card.wornPreview != nil }, "the sheet never landed")
        stepPastTheWatch(rig)
        #expect(cover(rig, entry.id)?.preview != nil, "the marker kept its cover")
        #expect(!isLooping(rig))
    }

    /// A text post is on the map with its words' glyph from the first look:
    /// the icon its author chose replaces it however late.
    @Test func anIconThatLandsOnADressedMarkerIsDrawn() async throws {
        let icons = LateIcons(.sheet(AnimatedIconSheet(sheet: solid(), frameCount: 1, columns: 1, frameDuration: 0.1)))
        let (rig, entry) = try waiting(pin(.text, icon: "spin"), icons: icons)
        #expect(rig.store.drawnCount == 1)
        #expect(icon(rig, entry.id) === MapFacePicture.wordsGlyph)
        #expect(await settle { entry.view.card.wornIcon != nil }, "the icon never landed")
        stepPastTheWatch(rig)
        let shown = try #require(icon(rig, entry.id))
        #expect(shown !== MapFacePicture.wordsGlyph, "the marker kept its glyph")
    }

    private func icon(_ rig: MapLoadRig, _ id: String) -> CGImage? {
        guard case .icon(let image)? = rig.scene.pictures[id]?.content else { return nil }
        return image
    }

    /// The author's face of a text marker is read again too: the card the
    /// hero flies and the picture the scene holds are taken from one state.
    @Test func anAvatarThatLandsOnADressedMarkerIsReadAgain() async throws {
        let (rig, entry) = try waiting(pin(.text, avatar: "mock://late/avatar"))
        let version = try #require(rig.scene.pictureVersions[entry.id])
        #expect(await settle { entry.view.card.textAvatar != nil }, "the author's face never landed")
        stepPastTheWatch(rig)
        #expect(rig.scene.pictureVersions[entry.id] == version + 1, "the picture was not taken again, once")
        #expect(!isLooping(rig))
    }

    /// The marker left the map while its cover was on its way.
    @Test func aRemovedMarkersCoverDrawsNothing() async throws {
        let (rig, entry) = try waiting(pin(.photo, cover: "mock://late/removed"))
        rig.store.remove([entry.marker])
        #expect(await settle { entry.view.card.imageView.image != nil }, "the cover never landed")
        #expect(!isLooping(rig), "a marker that left the map woke the loop")
        stepPastTheWatch(rig)
        #expect(rig.store.drawnCount == 0)
        #expect(rig.scene.pictures[entry.id] == nil)
    }

    /// The marker was given another post while the first one's cover was on
    /// its way: that cover reports nothing.
    @Test func aCoverForThePostAMarkerNoLongerShowsReportsNothing() async throws {
        let pipeline = ImagePipeline(fetcher: PlaceholderImageFetcher())
        let (reused, control) = (MapMarkerView(), MapMarkerView())
        var reports = 0
        reused.onPictureChange = { reports += 1 }
        reused.configure(with: pin(.photo, cover: "mock://late/first"), imagePipeline: pipeline)
        let next = MapPin(postID: PostID("next"), latitude: 0, longitude: 0, thumbnailURL: nil, kind: .photo)
        reused.configure(with: next, imagePipeline: pipeline)
        // The same cover, asked by a marker that keeps its post.
        control.configure(with: pin(.photo, cover: "mock://late/first"), imagePipeline: pipeline)
        #expect(await settle { control.heroImage != nil }, "the cover never landed")
        for _ in 0..<5 { await Task.yield() }
        #expect(reused.heroImage == nil)
        #expect(reports == 0)
    }

    private func solid() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 32, height: 16)).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 32, height: 16))
        }
    }

    /// A catalogue of one preview sheet, read from disk the first time it is
    /// asked for.
    private func previews() throws -> AnimatedIconCatalog {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try #require(solid().pngData()).write(to: folder.appendingPathComponent("sheet.png"))
        let manifest = """
        [{"id": "wave", "kind": "sheet", "asset": "sheet.png", "frameCount": 2, "frameMS": 33, "cellPX": 16, "columns": 2}]
        """
        try Data(manifest.utf8).write(to: folder.appendingPathComponent("previews.json"))
        return AnimatedIconCatalog(
            bundle: try #require(Bundle(url: folder)), manifest: "previews", priorityClass: .standard, registry: nil
        )
    }
}

/// An icon source that never has its art in memory.
@MainActor
private final class LateIcons: AnimatedIconProviding {
    private let art: AnimatedIconArt
    init(_ art: AnimatedIconArt) { self.art = art }

    func cached(_ id: String) -> AnimatedIconArt? { nil }
    func art(for id: String) async throws -> AnimatedIconArt { art }
}
