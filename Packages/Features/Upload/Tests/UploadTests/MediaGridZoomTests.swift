import Foundation
import Testing
import UIKit
@testable import Upload

/// The arithmetic of the picker's pinch (#3163): the level it lands on, and
/// where the grids stand on the way.
struct MediaGridZoomModelTests {
    private static let viewport = CGSize(width: 402, height: 874)
    private static let top: CGFloat = 116
    private static let bottom: CGFloat = 90
    private static let aspects: [CGFloat] = (0..<400).map { [0.75, 4.0 / 3, 1, 0.46, 4.2][$0 % 5] }

    private static func model(anchor: Int, aspects: [CGFloat] = aspects) -> MediaGridZoomModel {
        var geometries: [MediaGridLevel: MediaGridGeometry] = [:]
        for level in MediaGridLevel.allCases {
            geometries[level] = MediaGridGeometry(
                level: level, width: viewport.width, aspects: aspects, displayScale: 3
            )
        }
        return MediaGridZoomModel(
            geometries: geometries, anchor: anchor, viewport: viewport, top: top, bottom: bottom
        )
    }

    // MARK: - The level chosen on release

    private static let widths = model(anchor: 0).logWidths

    private static func landing(at share: CGFloat, from: MediaGridLevel, to: MediaGridLevel, velocity: CGFloat)
        -> MediaGridLevel {
        let start = widths[from] ?? 0
        let end = widths[to] ?? 0
        return MediaGridLanding.level(
            logWidth: start + (end - start) * share, velocity: velocity, from: from, widths: widths
        )
    }

    @Test func fingersAtRestTakeTheNearestLevel() {
        #expect(Self.landing(at: 0.3, from: .three, to: .one, velocity: 0) == .three)
        #expect(Self.landing(at: 0.7, from: .three, to: .one, velocity: 0) == .one)
        #expect(Self.landing(at: 0.3, from: .three, to: .five, velocity: 0) == .three)
        #expect(Self.landing(at: 0.7, from: .three, to: .five, velocity: 0) == .five)
    }

    @Test func movingFingersTakeTheLevelTheyHeadFor() {
        #expect(Self.landing(at: 0.2, from: .three, to: .one, velocity: 1) == .one)
        #expect(Self.landing(at: 0.2, from: .three, to: .five, velocity: -1) == .five)
    }

    /// Reversed midway: far on the way to one level, but going back.
    @Test func aReversedPinchGoesBackWhereItCameFrom() {
        #expect(Self.landing(at: 0.7, from: .three, to: .one, velocity: -1) == .three)
        #expect(Self.landing(at: 0.7, from: .three, to: .five, velocity: 1) == .three)
        #expect(Self.landing(at: 0.9, from: .three, to: .one, velocity: -1.5) == .three, "even from near the end")
    }

    /// Out and back, then still before letting go: the speed of the way back is
    /// over, and the nearest level takes it.
    @Test func fingersThatStoppedHaveNoSpeedLeft() {
        #expect(MediaGridLanding.velocity(-3, afterResting: 0.02) == -3)
        #expect(MediaGridLanding.velocity(-3, afterResting: 0.12) == 0)
        #expect(Self.landing(at: 0.75, from: .three, to: .one, velocity: 0) == .one)
    }

    @Test func aLevelJustOvershotIsStillTheOneReached() {
        #expect(Self.landing(at: 0.1, from: .three, to: .one, velocity: 1.5) == .one)
        // From five, a pinch that ends a little past three was going to three.
        let past = (Self.widths[.three] ?? 0) + 0.08
        #expect(MediaGridLanding.level(logWidth: past, velocity: 2, from: .five, widths: Self.widths) == .three)
    }

    @Test func oneWideGestureCrossesTwoLevels() {
        #expect(Self.landing(at: 0.8, from: .five, to: .one, velocity: 2) == .one)
        #expect(Self.landing(at: 0.8, from: .one, to: .five, velocity: -2) == .five)
    }

    @Test func itStopsAtBothEnds() {
        #expect(MediaGridLanding.level(logWidth: 0, velocity: -9, from: .three, widths: Self.widths) == .five)
        #expect(MediaGridLanding.level(logWidth: 20, velocity: 9, from: .three, widths: Self.widths) == .one)
    }

    // MARK: - Past the ends

    @Test func pastTheLastLevelTheGridGivesALittle() {
        let model = Self.model(anchor: 0)
        let end = model.logWidth(of: .one)
        #expect(model.resisted(end - 0.1) == end - 0.1, "between two levels it follows the fingers")
        let pulled = model.resisted(end + 2)
        #expect(pulled > end && pulled < end + MediaGridZoomModel.give)
        let low = model.logWidth(of: .five)
        #expect(model.resisted(low - 2) > low - MediaGridZoomModel.give)
        #expect(abs(model.unresisted(model.resisted(end + 0.3)) - (end + 0.3)) < 0.001, "caught again, it carries on")
    }

    // MARK: - The photo stays in place

    /// A grid at rest is where the pinch starts and where it ends: drawn there,
    /// it must be exactly the album's own.
    @Test(arguments: MediaGridLevel.allCases, [0, 1, 2, 4, 200, 397, 399])
    func aGridAtRestIsDrawnWhereTheAlbumIs(level: MediaGridLevel, anchor: Int) throws {
        let model = Self.model(anchor: anchor)
        let offset = model.restingOffset(at: level, keepingCenter: 400)
        let pose = model.pose(at: level, offset: offset)
        let placement = try #require(model.placement(of: level, at: pose))

        #expect(abs(placement.scale - 1) < 0.0001)
        #expect(abs(placement.origin.x) < 0.01)
        #expect(abs(placement.origin.y + offset) < 0.01)
        let clamped = model.clamped(pose)
        #expect(abs(clamped.center.x - pose.center.x) < 0.01, "nothing pushes it away")
        #expect(abs(clamped.center.y - pose.center.y) < 0.01)
        #expect(model.opacity(of: level, at: pose.logWidth) == 1)
        if let above = level.larger { #expect(model.opacity(of: above, at: pose.logWidth) == 0) }
    }

    @Test(arguments: MediaGridLevel.allCases, [0, 5, 200, 399])
    func thePinchedPhotoIsInViewOnceSettled(level: MediaGridLevel, anchor: Int) throws {
        let model = Self.model(anchor: anchor)
        for height in [CGFloat(140), 437, 760] {
            let offset = model.restingOffset(at: level, keepingCenter: height)
            let geometry = try #require(model.geometries[level])
            let photo = geometry.frame(at: anchor).offsetBy(dx: 0, dy: -offset)
            let seen = photo.intersection(
                CGRect(x: 0, y: Self.top, width: 402, height: 874 - Self.top - Self.bottom)
            )
            #expect(seen.height > min(photo.height, 60) / 2, "\(level) \(anchor) at \(height): \(photo)")
        }
    }

    @Test func theAlbumNeverLeavesAGapUnderTheBars() throws {
        for anchor in [0, 399] {
            let model = Self.model(anchor: anchor)
            for level in MediaGridLevel.allCases {
                let geometry = try #require(model.geometries[level])
                for height in [CGFloat(0), 437, 874] {
                    let offset = model.restingOffset(at: level, keepingCenter: height)
                    #expect(offset >= -Self.top)
                    #expect(geometry.contentHeight - offset >= 874 - Self.bottom - 0.01)
                }
            }
        }
    }

    /// An album of one photo, or of a few, hangs from the top at every level.
    @Test func aShortAlbumStaysAtItsTop() {
        let model = Self.model(anchor: 0, aspects: [4.0 / 3])
        for level in MediaGridLevel.allCases {
            #expect(model.restingOffset(at: level, keepingCenter: 600) == -Self.top)
            let pose = model.pose(at: level, offset: -Self.top)
            #expect(abs(model.clamped(pose).center.y - pose.center.y) < 0.01)
        }
    }

    /// Wherever the fingers go, some grid covers every edge of the screen.
    @Test(arguments: [0, 2, 3, 4, 7, 200, 398, 399])
    func noStripIsLeftUncoveredOnTheWay(anchor: Int) throws {
        let model = Self.model(anchor: anchor)
        let low = model.logWidth(of: .five)
        let high = model.logWidth(of: .one)
        for step in 0...40 {
            let logWidth = low + (high - low) * CGFloat(step) / 40
            for x in [CGFloat(-60), 60, 201, 340, 460] {
                for y in [CGFloat(100), 437, 800] {
                    let asked = MediaGridZoomModel.Pose(logWidth: logWidth, center: CGPoint(x: x, y: y))
                    let pose = model.clamped(asked)
                    let extents = MediaGridLevel.allCases
                        .compactMap { model.placement(of: $0, at: pose)?.extent }
                    let left = extents.map(\.minX).min() ?? 1
                    let right = extents.map(\.maxX).max() ?? 0
                    let above = extents.map(\.minY).min() ?? 999
                    #expect(left <= 0.01 && right >= 401.99, "step \(step), asked \(x): \(left)...\(right)")
                    #expect(above <= Self.top + 0.01, "step \(step), asked \(y): \(above)")
                }
            }
        }
    }

    /// At the top of the album and at its bottom, the fingers still down on a
    /// level: the grid already stands where it will rest, so the rows the other
    /// grid had beyond it are not needed any more.
    @Test(arguments: [0, 10, 389, 399], [MediaGridLevel.five, .three])
    func atALevelTheAlbumsEndsAreItsOwn(anchor: Int, level: MediaGridLevel) throws {
        let model = Self.model(anchor: anchor)
        let logWidth = model.logWidth(of: level)
        let larger = try #require(level.larger)
        #expect(model.joining(of: larger, at: logWidth) == 0)
        #expect(model.joining(of: larger, at: logWidth + 0.05) < 0.2, "and they leave little by little")
        for y in [CGFloat(100), 437, 800] {
            let pose = model.clamped(.init(logWidth: logWidth, center: CGPoint(x: 201, y: y)))
            let extent = try #require(model.placement(of: level, at: pose)?.extent)
            // Within a gutter: the other grid's, at another scale.
            #expect(extent.minY <= Self.top + 2, "asked \(y): \(extent)")
            #expect(extent.maxY >= 874 - Self.bottom - 2, "asked \(y): \(extent)")
        }
    }

    /// Pulled in past five per row, the small grid is alone: it stands in the
    /// middle, the same margin on both sides, never a strip on one.
    @Test(arguments: [0, 2, 4, 11, 13])
    func pastTheSmallestLevelTheGridIsInTheMiddle(anchor: Int) throws {
        let model = Self.model(anchor: anchor)
        let logWidth = model.logWidth(of: .five) - 0.11
        for x in [CGFloat(30), 201, 390] {
            let pose = model.clamped(.init(logWidth: logWidth, center: CGPoint(x: x, y: 437)))
            let extent = try #require(model.placement(of: .five, at: pose)?.extent)
            #expect(abs(extent.minX - (402 - extent.maxX)) < 0.01, "asked \(x): \(extent)")
        }
    }

    /// The limits move with the width: crossing a level never makes a jump.
    @Test func theWayThroughALevelIsSmooth() {
        for anchor in [0, 4, 201] {
            let model = Self.model(anchor: anchor)
            let low = model.logWidth(of: .five) - 0.1
            let high = model.logWidth(of: .one) + 0.1
            for asked in [CGPoint(x: 40, y: 300), CGPoint(x: 380, y: 700)] {
                var last: CGPoint?
                for step in 0...2_000 {
                    let logWidth = low + (high - low) * CGFloat(step) / 2_000
                    let at = model.clamped(.init(logWidth: logWidth, center: asked)).center
                    if let last {
                        let jump = hypot(at.x - last.x, at.y - last.y)
                        #expect(jump < 16, "photo \(anchor), step \(step): \(jump)")
                    }
                    last = at
                }
            }
        }
    }

    // MARK: - The grid

    @Test func aWholePhotoWearsItsOwnShape() {
        let geometry = MediaGridGeometry(level: .one, width: 402, aspects: [0.75, 4.0 / 3, 1, 0.225, 4], displayScale: 3)
        #expect(geometry.side == 398)
        for (index, aspect) in [0.75, 4.0 / 3, 1, 0.225, 4].enumerated() {
            let frame = geometry.frame(at: index)
            #expect(abs(frame.width / frame.height - aspect) < aspect * 0.01)
            if index > 0 { #expect(abs(frame.minY - geometry.frame(at: index - 1).maxY - 2) < 0.01) }
        }
        #expect(abs(geometry.contentHeight - geometry.frame(at: 4).maxY - 2) < 0.01)
    }

    @Test(arguments: [CGFloat(320), 375, 390, 402, 440], MediaGridLevel.allCases)
    func theTilesFillEveryWidth(width: CGFloat, level: MediaGridLevel) {
        let geometry = MediaGridGeometry(
            level: level, width: width, aspects: Array(repeating: 1, count: 5), displayScale: 3
        )
        let last = geometry.frame(at: level.columns - 1)
        #expect(last.maxX <= width - 2 + 0.01)
        #expect(last.maxX > width - 4, "\(level) at \(width) leaves \(width - last.maxX)")
    }

    @Test(arguments: MediaGridLevel.allCases)
    func aLookupFindsTheTilesOnScreen(level: MediaGridLevel) {
        let geometry = MediaGridGeometry(level: level, width: 402, aspects: Self.aspects, displayScale: 3)
        for top in stride(from: CGFloat(0), to: geometry.contentHeight - 700, by: 331) {
            let found = geometry.indexes(from: top, to: top + 700)
            let expected = (0..<400).filter {
                let frame = geometry.frame(at: $0)
                return frame.maxY > top && frame.minY < top + 700
            }
            #expect(expected.allSatisfy(found.contains), "\(level) at \(top)")
            #expect(found.count <= expected.count + 2 * level.columns)
        }
        for index in [0, 7, 201, 399] {
            let frame = geometry.frame(at: index)
            #expect(geometry.index(nearest: CGPoint(x: frame.midX, y: frame.midY)) == index)
        }
        #expect(geometry.index(nearest: CGPoint(x: 9_999, y: 9_999_999)) == 399)
        #expect(MediaGridGeometry(level: level, width: 402, aspects: []).index(nearest: .zero) == nil)
    }

    @Test func rightToLeftTheFirstPhotoIsOnTheRight() {
        let mirrored = MediaGridGeometry(level: .five, width: 402, aspects: Self.aspects, isMirrored: true)
        #expect(mirrored.frame(at: 0).minX > mirrored.frame(at: 4).minX)
        #expect(mirrored.index(nearest: CGPoint(x: 395, y: 10)) == 0)
    }
}

// MARK: - The screen

/// The picker with its pinch: the level shared and kept, the selection held, and
/// never an empty tile.
@MainActor
struct MediaPickerPinchTests {
    private final class Library: MediaLibraryReading {
        let access: MediaLibraryAccess
        let contents: [[MediaLibraryItem]]
        /// Set, and no thumbnail comes any more.
        var isSilent = false

        init(contents: [[MediaLibraryItem]], access: MediaLibraryAccess = .granted) {
            self.contents = contents
            self.access = access
        }

        func requestAccess() async -> MediaLibraryAccess { access }
        func presentLimitedPicker(from host: UIViewController) {}
        func videoFile(for item: MediaLibraryItem.ID) async -> URL? { nil }
        func albums() async -> [MediaLibraryAlbum] {
            contents.indices.map { MediaLibraryAlbum(id: "\($0)", title: "Album \($0)", count: contents[$0].count) }
        }
        func items(in album: MediaLibraryAlbum.ID) async -> [MediaLibraryItem] { contents[Int(album) ?? 0] }
        func thumbnail(for item: MediaLibraryItem.ID, size: CGSize) async -> UIImage? {
            guard !isSilent else { return nil }
            return UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).image { $0.fill(.infinite) }
        }
    }

    private struct Screen {
        let picker: MediaPickerViewController
        let window: UIWindow
        let library: Library
        let store: MediaGridLevelStore
        @MainActor var page: MediaAlbumPageView {
            get throws { try #require(picker.debugActivePage) }
        }
        @MainActor func close() {
            window.isHidden = true
            window.rootViewController = nil
        }
    }

    private static func items(_ count: Int, prefix: String = "p") -> [MediaLibraryItem] {
        (0..<count).map {
            MediaLibraryItem(
                id: "\(prefix)\($0)", kind: $0 % 4 == 3 ? .video(duration: 12) : .photo,
                aspectRatio: $0.isMultiple(of: 2) ? 0.75 : 4.0 / 3
            )
        }
    }

    private static func store() throws -> MediaGridLevelStore {
        MediaGridLevelStore(defaults: try #require(UserDefaults(suiteName: "picker-pinch-\(UUID().uuidString)")))
    }

    private func open(_ library: Library, store: MediaGridLevelStore? = nil) async throws -> Screen {
        let store = try store ?? Self.store()
        let picker = MediaPickerViewController(library: library, levels: store) { _ in UIViewController() }
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.rootViewController = UINavigationController(rootViewController: picker)
        window.isHidden = false
        window.layoutIfNeeded()
        try await settle(until: { !picker.debugItems.isEmpty || !picker.debugIsLoading })
        window.layoutIfNeeded()
        return Screen(picker: picker, window: window, library: library, store: store)
    }

    private func settle(until condition: () throws -> Bool) async throws {
        for _ in 0..<300 {
            if try condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    /// A pinch from start to end, landed at once.
    private func pinch(_ page: MediaAlbumPageView, at point: CGPoint, by scale: CGFloat) {
        let stage = page.debugPinch(at: point)
        for step in 1...10 { stage.move(to: point, scale: pow(scale, CGFloat(step) / 10)) }
        stage.release(velocity: 0)
        stage.finish()
    }

    /// Upright, on its side, held by its middle or by its edge: from three to one
    /// per row the fingers stay on the photo.
    @Test(arguments: [CGPoint(x: 200, y: 400), CGPoint(x: 40, y: 350), CGPoint(x: 390, y: 505)])
    func thePhotoStaysUnderTheFingers(point: CGPoint) async throws {
        let screen = try await open(Library(contents: [Self.items(300)]))
        defer { screen.close() }
        let page = try screen.page
        for start in [CGFloat(4_000), 4_133, 4_180] {
            page.setLevel(.three)
            page.grid.setContentOffset(CGPoint(x: 0, y: start), animated: false)
            page.grid.layoutIfNeeded()
            let inAlbum = CGPoint(x: point.x, y: point.y + page.grid.contentOffset.y)
            let index = try #require(page.gridLayout.geometry.index(nearest: inAlbum))
            pinch(page, at: point, by: 3.02)
            #expect(page.level == .one)
            let frame = page.debugFrame(of: index)
            #expect(frame.insetBy(dx: -4, dy: -4).contains(point), "photo \(index): \(frame)")
        }
    }

    @Test func aPinchChangesTheLevelAndKeepsThePhoto() async throws {
        let screen = try await open(Library(contents: [Self.items(300)]))
        defer { screen.close() }
        let page = try screen.page
        #expect(page.level == .three, "the first opening")
        page.grid.setContentOffset(CGPoint(x: 0, y: 4_000), animated: false)
        page.grid.layoutIfNeeded()
        let point = CGPoint(x: 200, y: 400)
        let index = try #require((0..<300).first { page.debugFrame(of: $0).contains(point) })

        pinch(page, at: point, by: 2.8)
        #expect(page.level == .one)
        let whole = page.debugFrame(of: index)
        #expect(whole.insetBy(dx: -1, dy: -1).contains(point), "one per row: \(whole)")

        pinch(page, at: point, by: 1 / 2.8)
        #expect(page.level == .three)
        pinch(page, at: point, by: 0.55)
        #expect(page.level == .five)
        let frame = page.debugFrame(of: index)
        #expect(abs(frame.midY - point.y) < 90, "five per row: \(frame)")
        #expect(page.grid.isScrollEnabled, "and the album scrolls again")
        #expect(page.zoom.stage == nil, "the pinch's grids are gone")
    }

    @Test func theLevelIsEveryAlbumsAndTheNextOpenings() async throws {
        let library = Library(contents: [Self.items(60), Self.items(60, prefix: "q")])
        let screen = try await open(library)
        defer { screen.close() }
        pinch(try screen.page, at: CGPoint(x: 200, y: 400), by: 0.5)

        #expect(screen.picker.debugPages.map(\.level) == [.five, .five])
        #expect(screen.store.level == .five)

        let again = try await open(library, store: screen.store)
        defer { again.close() }
        #expect(try again.page.level == .five)
        #expect(again.picker.debugPagePlaceholderCount(at: 1).isMultiple(of: 5), "and so do the bones")
        #expect(again.picker.debugPagePlaceholderCount(at: 1) > 30)
    }

    @Test func nothingElseMovesWhileTwoFingersHoldTheAlbum() async throws {
        let screen = try await open(Library(contents: [Self.items(60), Self.items(9, prefix: "q")]))
        defer { screen.close() }
        let page = try screen.page
        let pager = try #require(screen.picker.debugPager)
        let stage = page.debugPinch(at: CGPoint(x: 200, y: 400))
        stage.move(to: CGPoint(x: 200, y: 400), scale: 1.6)

        #expect(!pager.isPagingEnabled)
        #expect(!page.grid.isScrollEnabled)
        page.collectionView(page.grid, didSelectItemAt: IndexPath(item: 0, section: 0))
        #expect(screen.picker.debugSelection.isEmpty, "a pinch never selects")

        stage.release(velocity: 0)
        #expect(!pager.isPagingEnabled, "not before it has settled")
        stage.finish()
        #expect(pager.isPagingEnabled && page.grid.isScrollEnabled)
    }

    /// Stopped halfway between two albums by a pinch, the swipe ends on one.
    @Test func aPinchDuringASwipeLeavesNoAlbumHalfway() async throws {
        let screen = try await open(Library(contents: [Self.items(60), Self.items(9, prefix: "q")]))
        defer { screen.close() }
        let page = try screen.page
        let pager = try #require(screen.picker.debugPager)
        pager.scrub(to: 0.3)
        #expect(page.zoom.mayBegin(), "the album most in view takes the fingers")
        #expect(!screen.picker.debugPages[1].zoom.mayBegin(), "the other doesn't")

        let stage = page.debugPinch(at: CGPoint(x: 200, y: 400))
        stage.move(to: CGPoint(x: 200, y: 400), scale: 0.5)
        stage.release(velocity: 0)
        try await settle(until: { page.zoom.stage == nil && pager.pagingScrollView.contentOffset.x == 0 })

        #expect(pager.pagingScrollView.contentOffset.x == 0, "at \(pager.pagingScrollView.contentOffset.x)")
        #expect(pager.isPagingEnabled)
        #expect(page.level == .five)
    }

    @Test func numbersAndTheLimitAreRightInBothGrids() async throws {
        let screen = try await open(Library(contents: [Self.items(60)]))
        defer { screen.close() }
        let page = try screen.page
        for index in 0..<MediaPickerSelection.limit { screen.picker.debugTapItem(at: index) }
        let stage = page.debugPinch(at: CGPoint(x: 200, y: 300))
        stage.move(to: CGPoint(x: 200, y: 300), scale: 0.8)
        // The grid being reached is filled a few tiles a frame.
        for _ in 0..<12 { stage.move(to: CGPoint(x: 200, y: 300), scale: 0.8) }

        for level in [MediaGridLevel.five, .three] {
            let tiles = stage.debugTiles(at: level)
            #expect(tiles[1]?.debugOrder == 2, "\(level)")
            #expect(tiles[12]?.debugOrder == nil && tiles[12]?.debugIsDimmed == true, "\(level): past the limit")
            #expect(tiles[1]?.debugIsDimmed == false)
        }

        // The strip still answers: one given back, and every number follows.
        screen.picker.debugTapItem(at: 0)
        #expect(stage.debugTiles(at: .three)[1]?.debugOrder == 1)
        #expect(stage.debugTiles(at: .five)[1]?.debugOrder == 1)
        #expect(stage.debugTiles(at: .five)[12]?.debugIsDimmed == false)

        stage.release(velocity: -1)
        stage.finish()
        #expect(screen.picker.debugSelection == (1..<MediaPickerSelection.limit).map { "p\($0)" })
        let cell = try #require(page.grid.cellForItem(at: IndexPath(item: 1, section: 0)) as? MediaPickerGridCell)
        #expect(cell.tile.debugOrder == 1)
        #expect(cell.accessibilityValue == "Selected, number 1")
    }

    /// A fast pinch crosses the levels between two frames: each frame is whole
    /// all the same. Wherever a grid that shows reaches, there is a tile.
    @Test(arguments: MediaGridLevel.allCases, [CGFloat(0.3), 0.6, 0.95, 8])
    func aFastPinchLeavesNoHole(from level: MediaGridLevel, scale: CGFloat) async throws {
        let store = try Self.store()
        store.level = level
        let screen = try await open(Library(contents: [Self.items(200)]), store: store)
        defer { screen.close() }
        let point = CGPoint(x: 200, y: 400)
        let stage = try screen.page.debugPinch(at: point)
        stage.move(to: point, scale: scale)

        let whole = MediaGridLevel.allCases
            .filter { stage.model.opacity(of: $0, at: stage.pose.logWidth) >= 0.9 }
            .compactMap { stage.model.placement(of: $0, at: stage.pose) }
            .map { placement in
                // Its outer margin is empty at rest too, and grows with it.
                let margin = MediaGridGeometry.gutter * placement.scale + 1
                return placement.extent.insetBy(dx: margin, dy: margin)
            }
        #expect(!whole.isEmpty)
        let tiles = MediaGridLevel.allCases.flatMap { stage.debugTiles(at: $0).values }
            .map { (frame: $0.convert($0.bounds, to: stage).insetBy(dx: -3, dy: -3), alpha: $0.alpha) }
        var holes: [CGPoint] = []
        for x in stride(from: CGFloat(4), to: stage.bounds.width, by: 26) {
            for y in stride(from: CGFloat(4), to: stage.bounds.height, by: 26) {
                let spot = CGPoint(x: x, y: y)
                guard whole.contains(where: { $0.contains(spot) }) else { continue }
                let empty = tiles.reduce(CGFloat(1)) { $1.frame.contains(spot) ? $0 * (1 - $1.alpha) : $0 }
                if empty > 0.1 { holes.append(spot) }
            }
        }
        #expect(holes.isEmpty, "\(holes.count) spots with no photo, the first at \(String(describing: holes.first))")
    }

    /// The circle keeps its size on the screen while the photos are stretched.
    @Test func theCircleIsNotStretchedWithThePhoto() async throws {
        let screen = try await open(Library(contents: [Self.items(60)]))
        defer { screen.close() }
        let page = try screen.page
        let point = CGPoint(x: 200, y: 400)
        let stage = page.debugPinch(at: point)
        for scale in [CGFloat(1), 1.4, 2.2] {
            stage.move(to: point, scale: scale)
            let tile = try #require(stage.debugTiles(at: .three)[stage.model.anchor])
            tile.layoutIfNeeded()
            stage.move(to: point, scale: scale)
            let shown = tile.convert(tile.debugBadgeFrame, to: stage)
            let photo = tile.convert(tile.bounds, to: stage)
            #expect(abs(shown.width - 24) < 0.1, "at \(scale): \(shown.width)")
            #expect(abs(photo.maxX - shown.maxX - 6) < 0.1 && abs(shown.minY - photo.minY - 6) < 0.1)
        }
    }

    /// No thumbnail comes for the new level, as for a photo left in iCloud: the
    /// tiles keep the picture they had.
    @Test func aPictureStaysUntilItsSharperOneArrives() async throws {
        let screen = try await open(Library(contents: [Self.items(60)]))
        defer { screen.close() }
        let page = try screen.page
        func cells() -> [MediaPickerGridCell] { page.grid.visibleCells.compactMap { $0 as? MediaPickerGridCell } }
        try await settle(until: { !cells().isEmpty && cells().allSatisfy { $0.tile.picture != nil } })
        screen.library.isSilent = true
        let point = CGPoint(x: 200, y: 400)
        let stage = page.debugPinch(at: point)
        stage.move(to: point, scale: 1.8)
        #expect(stage.debugTiles(at: .three).values.contains { $0.picture != nil })
        #expect(stage.debugTiles(at: .one)[stage.model.anchor]?.picture != nil)
        stage.release(velocity: 2)
        stage.finish()

        #expect(page.level == .one)
        let shown = try #require(
            page.grid.cellForItem(at: IndexPath(item: stage.model.anchor, section: 0)) as? MediaPickerGridCell
        )
        #expect(shown.tile.picture != nil, "in the same turn the grid takes over")
    }

    @Test func reduceMotionChangesTheLevelWithoutFollowingTheFingers() async throws {
        let screen = try await open(Library(contents: [Self.items(60)]))
        defer { screen.close() }
        let page = try screen.page
        page.debugPinchPlainly(scale: 2.6, velocity: 0)
        #expect(page.level == .one && page.zoom.stage == nil)
        #expect(page.grid.isScrollEnabled)
        #expect(screen.store.level == .one)
        page.debugPinchPlainly(scale: 0.9, velocity: 0)
        #expect(page.level == .one, "too little to change it")
    }

    @Test func voiceOverGoesFromLevelToLevel() async throws {
        let screen = try await open(Library(contents: [Self.items(60)]))
        defer { screen.close() }
        let page = try screen.page
        // An album still to make its arrival is not on screen yet, and refuses.
        page.playReveal()
        func names() -> [String] {
            let cell = page.grid.visibleCells.first as? MediaPickerGridCell
            return (cell?.accessibilityCustomActions ?? []).map(\.name)
        }
        #expect(names() == ["Larger photos", "Smaller photos"])
        #expect(page.changeLevel(to: .one))
        page.endZoom()
        #expect(page.level == .one)
        #expect(names() == ["Smaller photos"])
        #expect((page.grid.accessibilityCustomActions ?? []).map(\.name) == ["Smaller photos"])
        page.changeLevel(to: .five)
        page.endZoom()
        #expect(names() == ["Larger photos"])
    }

    /// Held away from the photo's middle, spread, brought back and let go a
    /// little short: the album is where it was.
    @Test func outAndBackThePhotoReturnsToItsPlace() async throws {
        let screen = try await open(Library(contents: [Self.items(300)]))
        defer { screen.close() }
        let page = try screen.page
        page.setLevel(.one)
        page.grid.setContentOffset(CGPoint(x: 0, y: 9_000), animated: false)
        page.grid.layoutIfNeeded()
        let point = CGPoint(x: 90, y: 300)
        let stage = page.debugPinch(at: point)
        for scale in [CGFloat(1.4), 1, 0.8] { stage.move(to: point, scale: scale) }
        stage.release(velocity: 0)
        stage.finish()
        #expect(page.level == .one)
        #expect(abs(page.grid.contentOffset.y - 9_000) < 1, "\(page.grid.contentOffset.y)")
    }

    /// Photo after photo at one per row, then back to five: a whole screen of
    /// squares seen before, at three per row, is still there, whatever the whole
    /// photos weighed.
    @Test func wholePhotosNeverPushTheSquaresOut() async throws {
        let pictures = MediaTilePictures()
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        pictures.source = { _, size in
            UIGraphicsImageRenderer(size: size, format: format).image { $0.fill(.infinite) }
        }
        // An upright photo, filling its square as Photos gives it.
        let square = CGSize(width: 438, height: 584)
        let whole = CGSize(width: 1_320, height: 1_760)
        func fill(_ id: String, _ size: CGSize, quick: CGSize?) async throws {
            let tile = MediaPickerTileView()
            tile.configure(
                MediaAlbumPageView.Tile(item: MediaLibraryItem(id: id, kind: .photo), order: nil, isSelectable: true),
                level: quick == nil ? .five : .one
            )
            pictures.fill(tile, with: id, size: size, quick: quick)
            try await settle(until: { tile.picture?.size == size })
        }
        for index in 0..<70 { try await fill("p\(index)", square, quick: nil) }
        for index in 0..<12 { try await fill("p\(index)", whole, quick: square) }
        for index in 0..<70 { #expect(pictures.picture(of: "p\(index)") != nil, "photo \(index)") }
    }

    /// Under the real bars, at the album's very top: scrolling is off during a
    /// pinch, and the album must not lose their room with it.
    @Test func aPinchUnderTheBarsMovesNothingAsItBegins() async throws {
        let screen = try await open(Library(contents: [Self.items(300)]))
        defer { screen.close() }
        screen.picker.additionalSafeAreaInsets = UIEdgeInsets(top: 60, left: 0, bottom: 34, right: 0)
        screen.window.layoutIfNeeded()
        let page = try screen.page
        let top = page.grid.adjustedContentInset.top
        #expect(top >= 60)
        #expect(page.grid.contentOffset.y == -top)
        let point = CGPoint(x: 200, y: 400)
        let before = page.debugFrame(of: 0)
        let stage = page.debugPinch(at: point)
        #expect(page.debugFrame(of: 0) == before)
        #expect(page.grid.adjustedContentInset.top == top)
        stage.move(to: point, scale: 0.55)
        stage.release(velocity: 0)
        stage.finish()
        #expect(page.level == .five)
        #expect(page.grid.contentOffset.y == -top, "the first row rests under the bar, not behind it")
    }

    @Test func anAlbumOfOnePhotoAndAnEmptyOneBehave() async throws {
        let one = try await open(Library(contents: [Self.items(1), []]))
        defer { one.close() }
        let page = try one.page
        pinch(page, at: CGPoint(x: 200, y: 600), by: 3)
        #expect(page.level == .one)
        #expect(page.grid.contentOffset.y == -page.grid.adjustedContentInset.top)
        #expect(one.picker.debugPages[1].level == .one, "the empty one follows")
        #expect(!one.picker.debugPages[1].changeLevel(to: .three), "with nothing to pinch")
    }

    @Test func theLimitedAccessNoticeKeepsItsRoomAtEveryLevel() async throws {
        let screen = try await open(Library(contents: [Self.items(60)], access: .limited))
        defer { screen.close() }
        let page = try screen.page
        let reserve = screen.picker.debugNoticeReserve
        #expect(reserve > 0)
        for scale in [CGFloat(0.5), 1.7, 2.9] {
            pinch(page, at: CGPoint(x: 200, y: 400), by: scale)
            #expect(page.grid.contentInset.top == reserve)
            #expect(page.debugFrame(of: 0).minY >= page.grid.adjustedContentInset.top - 0.01
                || page.grid.contentOffset.y > -page.grid.adjustedContentInset.top)
        }
        #expect(page.level == .one)
    }

    /// Caught while it was landing, and let go again: nothing stays between two
    /// levels.
    @Test func aPinchCaughtWhileLandingCarriesOn() async throws {
        let screen = try await open(Library(contents: [Self.items(60)]))
        defer { screen.close() }
        let page = try screen.page
        let point = CGPoint(x: 200, y: 400)
        let first = page.debugPinch(at: point)
        first.move(to: point, scale: 1.7)
        first.release(velocity: 1)
        let before = first.pose
        let second = page.debugPinch(at: point)
        #expect(second === first, "the same grids, not new ones over them")
        second.move(to: point, scale: 1)
        #expect(abs(second.pose.logWidth - before.logWidth) < 0.01, "from where it was")
        second.release(velocity: -1)
        try await settle(until: { page.zoom.stage == nil })
        #expect(page.zoom.stage == nil && page.level == .three && page.grid.isScrollEnabled)
    }
}
