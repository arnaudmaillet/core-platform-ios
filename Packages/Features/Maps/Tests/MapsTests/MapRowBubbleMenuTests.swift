import CoreModels
import Testing
import UIKit
@testable import Maps

/// A long-pressed bubble opens its menu out of itself (#2757): each bubble
/// is the system's glass button, whose menu grows out of its glass — no
/// context menu on the cell, so no lift on top of the glass's own stretch,
/// no second scale, no blur, no platter, nothing cropped.
@MainActor
struct MapRowBubbleMenuTests {
    private static let paris = MapFavoritePlace(url: "https://example.test/place/city:paris", name: "Paris")

    private static func person(_ id: String, friend: Bool = false) -> MapRowContent.Entry {
        .person(MapRowContent.Person(
            favorite: MapFavorite(profileID: ProfileID(id), title: id.capitalized, handle: id),
            isFriend: friend, isFavorite: false
        ))
    }

    /// The bar on a window: the glass button is made on window attach (#46).
    private func makeBar() -> (MapFilterBarView, UIWindow) {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let bar = MapFilterBarView()
        bar.frame = CGRect(x: 0, y: 700, width: 402, height: MapFilterBarView.barHeight)
        window.addSubview(bar)
        window.makeKeyAndVisible()
        bar.setContent(MapRowContent(entries: [Self.person("ada"), .place(Self.paris), Self.person("bea", friend: true)]))
        bar.layoutIfNeeded()
        return (bar, window)
    }

    /// A long press opens the bubble's own menu, not a context menu on the
    /// cell: the button holds it, a tap stays its primary action.
    @Test func theLongPressIsTheBubblesOwnMenu() throws {
        let (bar, window) = makeBar()
        defer { window.isHidden = true }
        let cell = try #require(bar.debugCell(of: .person(ProfileID("bea"))))
        let bubble = cell.debugBubble
        #expect(bubble.configuration != nil, "the bubble is not the system's glass button")
        #expect(!bubble.showsMenuAsPrimaryAction, "a tap opens the menu instead of choosing")
        let menu = try #require(bubble.menu)
        #expect(menu.title == "Bea\n@bea", "the header lost the name and handle")
        #expect(menu.children.count == 1 && menu.children.first is UIDeferredMenuElement,
                "the verbs are not built as the menu opens: stale mute and favourite titles")
        // No context menu on the cell: its lift is what doubled the scale.
        let selector = #selector(UICollectionViewDelegate.collectionView(_:contextMenuConfigurationForItemsAt:point:))
        #expect(!bar.responds(to: selector), "the cell still lifts into a context menu")
        #expect(bubble.bounds.size == CGSize(width: MapRowCell.side, height: MapRowCell.side))
    }

    /// A tap on the bubble chooses its item, and only once.
    @Test func aTapOnTheBubbleChooses() throws {
        let (bar, window) = makeBar()
        defer { window.isHidden = true }
        var changes: [MapRowSelection?] = []
        bar.onSelectionChanged = { changes.append($0) }
        let cell = try #require(bar.debugCell(of: .place(Self.paris.url)))
        cell.debugBubble.sendActions(for: .primaryActionTriggered)
        #expect(changes.count == 1)
        #expect(try #require(bar.debugCell(of: .place(Self.paris.url))).isChosen)
        // The collection view's own selection never routes a second tap.
        let index = try #require(bar.debugItems.firstIndex(of: .place(Self.paris.url)))
        #expect(!bar.collectionView(bar.debugScrollView, shouldSelectItemAt: IndexPath(item: index, section: 0)))
        #expect(changes.count == 1)
    }

    /// The face and the fill ride in the glass, so the stretch carries
    /// them, and the bubble keeps its outline: round for a person, the
    /// rounded square for a place. No friend's oval in the row (#2922).
    @Test func theBubbleKeepsItsOutlineAndItsContent() throws {
        let (bar, window) = makeBar()
        defer { window.isHidden = true }
        let bea = try #require(bar.debugCell(of: .person(ProfileID("bea"))))
        #expect(bea.stretchesWithContent)
        #expect(!bea.showsFriendDome && !bea.isCutForFriendDome)
        #expect(bea.bubbleCornerRadius == MapRowCell.side / 2)
        let paris = try #require(bar.debugCell(of: .place(Self.paris.url)))
        #expect(paris.bubbleCornerRadius == MapRowCell.placeCornerRadius)
        #expect(paris.debugBubble.menu?.title == "Paris")
    }

    /// A drag that starts on a bubble still scrolls the row: the scroller
    /// takes the touch back from the button.
    @Test func aDragFromABubbleScrollsTheRow() throws {
        let (bar, window) = makeBar()
        defer { window.isHidden = true }
        let cell = try #require(bar.debugCell(of: .person(ProfileID("ada"))))
        #expect(bar.debugScrollView.touchesShouldCancel(in: cell.debugBubble))
    }
}
