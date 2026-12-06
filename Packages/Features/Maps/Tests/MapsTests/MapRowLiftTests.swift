import CoreModels
import Testing
import UIKit
@testable import Maps

/// A long-pressed bubble lifts as itself (#2757): the bubble, not the cell's
/// square snapshot; its own outline, a circle for a person and the rounded
/// square for a place; a clear platter; and the view's bounds coinciding
/// with the path (`LiftedPreview`'s rule), so the drop lands back on the
/// bubble's exact frame.
@MainActor
struct MapRowLiftTests {
    private static let paris = MapFavoritePlace(url: "https://example.test/place/city:paris", name: "Paris")

    private static func person(_ id: String, friend: Bool = false) -> MapRowContent.Entry {
        .person(MapRowContent.Person(
            favorite: MapFavorite(profileID: ProfileID(id), title: id.capitalized, handle: id),
            isFriend: friend, isFavorite: false
        ))
    }

    private func makeBar() -> MapFilterBarView {
        let bar = MapFilterBarView()
        bar.frame = CGRect(x: 0, y: 0, width: 402, height: MapFilterBarView.barHeight)
        bar.setContent(MapRowContent(entries: [Self.person("ada"), .place(Self.paris), Self.person("bea", friend: true)]))
        bar.layoutIfNeeded()
        return bar
    }

    /// The path's bounds are the view's: no displacement after the drop.
    private static func expectCoincides(_ preview: UITargetedPreview, sourceLocation: SourceLocation = #_sourceLocation) {
        let path = preview.parameters.visiblePath?.bounds ?? .null
        #expect(path == preview.view.bounds, "the path is off the view: the drop would land displaced",
                sourceLocation: sourceLocation)
    }

    @Test func aPersonLiftsAsARoundBubble() throws {
        let bar = makeBar()
        let cell = try #require(bar.debugCell(of: .person(ProfileID("bea"))))
        let preview = cell.liftPreview()
        #expect(preview.view.bounds.size == CGSize(width: MapRowCell.side, height: MapRowCell.side),
                "the lift is not the bubble")
        #expect(preview.view !== cell && preview.view !== cell.contentView, "the cell lifts, not its bubble")
        #expect(cell.liftCornerRadius == MapRowCell.side / 2, "a person's lift is not a circle")
        #expect(preview.parameters.backgroundColor == .clear, "a platter behind the round bubble")
        Self.expectCoincides(preview)
        // The friend's oval sits inside the bubble's circle: the path never cuts it.
        let oval = MapRowCell.domeRect().offsetBy(
            dx: (MapRowCell.side - MapRowCell.faceSide) / 2, dy: (MapRowCell.side - MapRowCell.faceSide) / 2
        )
        let path = try #require(preview.parameters.visiblePath)
        #expect(path.contains(CGPoint(x: oval.midX, y: oval.maxY - 1)), "the lift's outline crops the friend's oval")
    }

    @Test func aPlaceLiftsOnItsRoundedSquare() throws {
        let bar = makeBar()
        let cell = try #require(bar.debugCell(of: .place(Self.paris.url)))
        #expect(cell.liftCornerRadius == MapRowCell.placeCornerRadius)
        Self.expectCoincides(cell.liftPreview())
    }

    /// The bar hands the bubble's preview to the lift AND the drop, so the
    /// menu never falls back to the cell's snapshot on a rounded-rect platter.
    @Test func theBarLiftsAndDropsTheBubble() throws {
        let bar = makeBar()
        let collection = bar.debugScrollView
        let index = try #require(bar.debugItems.firstIndex(of: .person(ProfileID("ada"))))
        let path = IndexPath(item: index, section: 0)
        let configuration = UIContextMenuConfiguration(identifier: nil, previewProvider: nil, actionProvider: nil)
        let lift = try #require(bar.collectionView(collection, contextMenuConfiguration: configuration,
                                                   highlightPreviewForItemAt: path))
        let drop = try #require(bar.collectionView(collection, contextMenuConfiguration: configuration,
                                                   dismissalPreviewForItemAt: path))
        let cell = try #require(bar.debugCell(of: .person(ProfileID("ada"))))
        #expect(lift.view === drop.view, "the drop lands on another view than the lift's")
        #expect(lift.view.isDescendant(of: cell), "the lift is not this item's bubble")
        #expect(lift.view.bounds.size == CGSize(width: MapRowCell.side, height: MapRowCell.side))
    }
}
