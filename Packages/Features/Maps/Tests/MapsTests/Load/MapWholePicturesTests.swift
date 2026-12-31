import CoreGraphics
import CoreLocation
import CoreModels
import MediaCore
import MediaCoreFixtures
import Testing
import TestSupport
import UIKit
@testable import Maps

/// The decoded images the map holds follow the faces drawn, not the posts
/// received (#3166). 1,000 posts in one view held gigabytes: each marker kept
/// its whole cover and its clip's preview sheet, its face drawn or not.
@MainActor
@Suite(.serialized)
final class MapWholePicturesTests {
    private static let home = CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522)
    private let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("whole-pictures-\(UUID().uuidString)", isDirectory: true)

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: - The rule

    @Test func onlyTheSparesKeepTheirsWithNoFaceDrawn() {
        var pictures = MapWholePictures()
        let posts = (0..<40).map { "post\($0)" }
        let reduced = posts.flatMap { pictures.landed($0) }
        #expect(reduced == Array(posts.prefix(40 - MapWholePictures.spareCount)), "the oldest go first")
        #expect(pictures.spares == Array(posts.suffix(MapWholePictures.spareCount)))
    }

    @Test func aFaceDrawnNeverLetsGoAndOneThatLeavesIsASpare() {
        var pictures = MapWholePictures()
        let faces = Set((0..<40).map { "face\($0)" })
        let first = pictures.laid(faces) { $0 != "face7" }
        #expect(first.wanted == ["face7"], "a face drawn without its pictures wants them")
        #expect(first.reduced.isEmpty)
        #expect(faces.flatMap { pictures.landed($0) }.isEmpty)

        let second = pictures.laid(faces.subtracting(["face3"])) { _ in true }
        #expect(second.reduced.isEmpty && pictures.spares == ["face3"])
        let third = pictures.laid([]) { _ in true }
        #expect(third.reduced.count == 40 - MapWholePictures.spareCount)
        #expect(third.reduced.first == "face3", "the first to leave")
        pictures.remove(faces)
        #expect(pictures.spares.isEmpty && pictures.drawn.isEmpty)
    }

    // MARK: - The map

    /// 400 media posts in one view, each its own cover and its own sheet.
    @Test func theImagesHeldFollowTheFacesDrawn() async throws {
        let posts = crowd(400)
        let rig = try rig(posts)
        #expect(await rests(rig), "the crowd never came to rest")
        let faces = drawnFaces(rig)
        let most = faces.count + MapWholePictures.spareCount
        #expect(faces.count > 10 && most < posts.count / 2, "\(faces.count) faces drawn: the view proves nothing")

        let held = rig.heldCounts
        #expect((held["markers.covers"] ?? 0) <= most, "\(held["markers.covers"] ?? 0) covers for \(faces.count) faces")
        #expect((held["markers.sheets"] ?? 0) <= most, "\(held["markers.sheets"] ?? 0) sheets for \(faces.count) faces")
        // A picture is a cover and its sheet's first frame.
        #expect((held["faces.images"] ?? 0) <= 2 * most, "\(held["faces.images"] ?? 0) images behind the cells")
        // Every face drawn has its own, whole: a tap flies it.
        for id in faces {
            let view = try #require(rig.store.entry(id)?.view as? MapMarkerView)
            #expect(!view.wearsStill && view.card.wornPreview != nil, "a face drawn lost its pictures")
        }
        // And the others are still dressed: nothing on the map waits.
        #expect(rig.store.drawnCount == posts.count)
        #expect(rig.store.markers.allSatisfy {
            (rig.store.entry(for: $0)?.view as? MapMarkerView)?.isDressed == true
        })
    }

    /// The map goes in on a corner of the crowd: the faces that come to be
    /// drawn show their picture from the still, and get their pictures back
    /// behind it. Not one of the faces is dressed again.
    @Test func aFaceThatComesBackShowsItsPictureAtOnceAndIsNotDrawnAgain() async throws {
        let rig = try rig(crowd(400))
        #expect(await rests(rig))
        let before = drawnFaces(rig), versions = rig.scene.pictureVersions
        rig.look(at: rig.centre, zoom: rig.zoom + 1.5)
        for _ in 0..<4 { rig.frame() }
        #expect(await rests(rig))
        let come = drawnFaces(rig).subtracting(before)
        #expect(!come.isEmpty, "no other face came to be drawn")
        for id in come {
            #expect(rig.scene.pictureVersions[id] == versions[id], "its face was drawn again")
            #expect(rig.scene.model.records[id]?.hasPicture == true, "a face with no picture")
            let view = try #require(rig.store.entry(id)?.view as? MapMarkerView)
            #expect(!view.wearsStill && view.card.wornPreview != nil, "its pictures did not come back")
        }
    }

    /// A close can land on a post whose face is not drawn: its card has its
    /// pictures at once when they are in memory, and its cover either way.
    @Test func aMarkerAboutToFlyHasItsPicturesBack() async throws {
        let rig = try rig(crowd(400))
        #expect(await rests(rig))
        let still = try #require(rig.ids.first {
            (rig.store.entry($0)?.view as? MapMarkerView)?.wearsStill == true
        })
        let view = try #require(rig.store.entry(still)?.view as? MapMarkerView)
        #expect(view.card.imageView.image != nil && view.card.wornPreview == nil)
        #expect(view.card.wholeCover == nil, "a still offered as a full picture")
        _ = try await rig.store.previewCatalog?.art(for: try #require(view.representedPin?.previewSheetID))
        rig.store.bringBackPictures(still)
        #expect(view.card.wornPreview != nil, "not in this turn")
        #expect(view.card.wholeCover != nil)
    }

    // MARK: - Not made twice (#3238)

    /// The map goes away and comes back: every post it finds again wears its
    /// still at once, and not one still is made a second time.
    @Test func aPostThatComesBackHasItsPictureAndMakesNone() async throws {
        let rig = try rig(crowd(400))
        #expect(await rests(rig))
        let made = await rig.store.stillMaker.made
        #expect(made > 0 && rig.store.stills.count > 0)
        let known = Set(rig.ids.compactMap { rig.store.entry($0)?.view as? MapMarkerView }
            .filter(\.wearsStill).compactMap { $0.representedPin?.postID })

        rig.look(at: CLLocationCoordinate2D(latitude: -41, longitude: 174), zoom: 13)
        for _ in 0..<4 { rig.frame() }
        #expect(rig.ids.isEmpty, "the premise: they all left")
        rig.look(at: Self.home, zoom: 13)
        for post in known {
            let id = try #require(rig.id(post))
            let view = try #require(rig.store.entry(id)?.view as? MapMarkerView)
            #expect(view.isDressed && view.wearsStill, "\(post) waits for a picture it had")
        }
        #expect(await rig.rest())
        #expect(await settle { rig.store.stillTasks.isEmpty })
        // Those that had never been reduced may be now.
        let again = await rig.store.stillMaker.made - made
        #expect(again <= 2 * (rig.ids.count - known.count), "\(again) stills for \(rig.ids.count - known.count) new ones")
    }

    /// A post that leaves takes its still's work with it.
    @Test func aPostThatLeavesWaitsForNoStill() async throws {
        let rig = try rig(crowd(400))
        #expect(await settle { rig.frame(); return !rig.store.stillTasks.isEmpty }, "no still was ever asked for")
        let asked = Array(rig.store.stillTasks.values)
        rig.look(at: CLLocationCoordinate2D(latitude: -41, longitude: 174), zoom: 13)
        #expect(rig.store.stillTasks.isEmpty)
        #expect(!asked.contains { !$0.isCancelled })
    }

    @Test func theStillsKeptAreBoundedAndOfThePictureThePostHasNow() throws {
        let still = try #require(picture(CGSize(width: 4, height: 4)).cgImage)
        var stills = MapMarkerStills()
        let posts = crowd(MapMarkerStills.most + 20)
        for post in posts { stills.keep(still, of: post) }
        #expect(stills.count == MapMarkerStills.most)
        #expect(stills.still(of: posts[0]) == nil, "the oldest goes first")
        let last = try #require(posts.last)
        #expect(stills.still(of: last) === still)
        let other = MapPin(
            postID: last.postID, latitude: 0, longitude: 0, thumbnailURL: last.thumbnailURL, kind: .video,
            previewSheetID: "another"
        )
        #expect(stills.still(of: other) == nil, "a picture it no longer has")
    }

    /// The still is the picture its face shows: the same shape, an atlas
    /// cell's short side.
    @Test func aStillIsThePictureReduced() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let cover = try #require(UIGraphicsImageRenderer(size: CGSize(width: 800, height: 1_200), format: format).image {
            UIColor.systemTeal.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: 800, height: 1_200))
        }.cgImage)
        let still = try #require(MapMarkerStill.made(of: cover))
        #expect(still.width == MapFacesAtlas.cell && still.height == MapFacesAtlas.cell * 3 / 2)
        #expect(MapFaceAspect.of(still) == MapFaceAspect.of(cover))
        #expect(abs(MapFacePicture.luminance(of: still) - MapFacePicture.luminance(of: cover)) < 0.01)
    }

    // MARK: - The crowd

    private func crowd(_ count: Int) -> [MapPin] {
        MapLoadRig.field("crowd", around: Self.home, zoom: 13, rows: count / 20, columns: 20, spacing: 20)
            .enumerated().map { index, pin in
                MapPin(
                    postID: pin.postID, latitude: pin.latitude, longitude: pin.longitude,
                    thumbnailURL: URL(string: "mock://cover/crowd-\(index)?w=64&h=96"), kind: .video,
                    likeCount: pin.likeCount, previewSheetID: "clip-\(index)"
                )
            }
    }

    private func rig(_ posts: [MapPin]) throws -> MapLoadRig {
        // The covers in memory, so each lands before its sheet does.
        let pipeline = ImagePipeline(fetcher: PlaceholderImageFetcher())
        for post in posts {
            pipeline.store(picture(CGSize(width: 32, height: 48)), for: try #require(post.thumbnailURL))
        }
        let rig = try MapLoadRig(
            posts: posts, centre: Self.home, zoom: 13, imagePipeline: pipeline, previewCatalog: try sheets(posts.count)
        )
        rig.look(at: Self.home, zoom: 13)
        return rig
    }

    private func picture(_ size: CGSize) -> UIImage {
        UIGraphicsImageRenderer(size: size).image {
            UIColor.systemTeal.setFill()
            $0.fill(CGRect(origin: .zero, size: size))
        }
    }

    private func drawnFaces(_ rig: MapLoadRig) -> Set<String> {
        Set(rig.scene.model.records.values.filter { $0.tier?.isFace == true }.map(\.id))
    }

    /// Every sheet landed, nothing moves, and whoever has to let go or take
    /// back has.
    private func rests(_ rig: MapLoadRig) async -> Bool {
        guard await rig.rest() else { return false }
        return await settle {
            for _ in 0..<4 { rig.frame() }
            let views = rig.ids.compactMap { rig.store.entry($0)?.view as? MapMarkerView }
            let whole = views.count { !$0.wearsStill }
            // Its cover, then its sheet's first frame.
            return views.allSatisfy { $0.coverVersion == 2 } && whole == rig.store.pictures.drawn.count + rig.store.pictures.spares.count
                && rig.store.pictures.drawn.allSatisfy { (rig.store.entry($0)?.view as? MapMarkerView)?.wearsStill == false }
        }
    }

    /// A catalogue of `count` clips' sheets, each decoded on its own.
    private func sheets(_ count: Int) throws -> AnimatedIconCatalog {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try #require(picture(CGSize(width: 32, height: 24)).pngData()).write(to: folder.appendingPathComponent("sheet.png"))
        let entries = (0..<count).map {
            #"{"id": "clip-\#($0)", "kind": "sheet", "asset": "sheet.png", "frameCount": 2, "frameMS": 33, "cellPX": 16, "columns": 2}"#
        }
        try Data("[\(entries.joined(separator: ","))]".utf8).write(to: folder.appendingPathComponent("previews.json"))
        return AnimatedIconCatalog(
            bundle: try #require(Bundle(url: folder)), manifest: "previews", priorityClass: .standard, registry: nil
        )
    }
}
