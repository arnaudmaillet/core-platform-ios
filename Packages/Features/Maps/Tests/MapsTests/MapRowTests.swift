import CoreModels
import DesignSystem
import Foundation
import Testing
import UIKit
@testable import Maps

/// The map's ONE row (#2703, #2712): every item in its own glass bubble,
/// round people and square places, no 🔍 and no separator, and a single
/// selection — a tap selects (the bubble fills with the primary colour), a
/// tap on another switches, a second tap returns to everyone.
@MainActor
struct MapRowTests {
    private static let paris = MapFavoritePlace(url: "https://example.test/place/city:paris", name: "Paris")

    private static func person(_ id: String, friend: Bool = false, favorite: Bool = false) -> MapRowContent.Entry {
        .person(MapRowContent.Person(
            favorite: MapFavorite(profileID: ProfileID(id), title: id.capitalized, handle: id),
            isFriend: friend, isFavorite: favorite
        ))
    }

    private static let content = MapRowContent(entries: [
        person("ada", favorite: true), .place(paris), person("bea", friend: true)
    ])

    // MARK: - One selection

    @Test func aTapSelectsAnotherSwitchesTheSameReturnsToEveryone() {
        let ada = MapRowSelection.person(ProfileID("ada"))
        let paris = MapRowSelection.place(Self.paris.url)
        #expect(MapRowSelection.afterTap(ada, current: nil) == ada)
        #expect(MapRowSelection.afterTap(paris, current: ada) == paris)
        #expect(MapRowSelection.afterTap(paris, current: paris) == nil)
    }

    /// The filter the map's query carries: a person's posts, and for a place
    /// everyone's — no place filter exists on the wire.
    @Test func aPersonFiltersAPlaceDoesNot() {
        #expect(MapRowSelection.person(ProfileID("ada")).filter == .profile(ProfileID("ada")))
        #expect(MapRowSelection.place(Self.paris.url).filter == nil)
    }

    // MARK: - The bar

    private func makeBar(_ content: MapRowContent = Self.content) -> MapFilterBarView {
        let bar = MapFilterBarView()
        bar.frame = CGRect(x: 0, y: 0, width: 402, height: MapFilterBarView.barHeight)
        bar.setContent(content)
        bar.layoutIfNeeded()
        return bar
    }

    /// No 🔍 and no separator (#2712): the row is its people and places.
    @Test func theRowIsItsPeopleAndPlacesAlone() {
        let bar = makeBar()
        #expect(bar.debugItems == [.person(ProfileID("ada")), .place(Self.paris.url), .person(ProfileID("bea"))])
    }

    /// A tap selects and says so; another tap switches; the same one again
    /// returns to everyone. Each change is one tick (#1886).
    @Test func theBarHasOneSelection() {
        let bar = makeBar()
        var changes: [MapRowSelection?] = []
        bar.onSelectionChanged = { changes.append($0) }
        let recorder = HapticRecorder()
        var now: TimeInterval = 0
        recorder.clock = { now }
        Haptics.$recorder.withValue(recorder) {
            bar.tap(.person(ProfileID("bea")))
            now += 1
            bar.tap(.place(Self.paris.url))
            now += 1
            bar.tap(.place(Self.paris.url))
        }
        #expect(changes == [.person(ProfileID("bea")), .place(Self.paris.url), nil])
        #expect(bar.selection == nil)
        #expect(recorder.played == [.tick, .tick, .tick], "\(recorder.played)")
    }

    /// THE BUBBLES: nothing filled at rest — a favourite wears nothing of its
    /// own any more — and the selection fills its bubble alone; a switch
    /// moves the fill, a second tap empties it.
    @Test func theSelectionFillsItsBubble() throws {
        let bar = makeBar()
        let ada = try #require(bar.debugCell(of: .person(ProfileID("ada"))))
        let paris = try #require(bar.debugCell(of: .place(Self.paris.url)))
        let bea = try #require(bar.debugCell(of: .person(ProfileID("bea"))))
        #expect(!ada.isFilled && !paris.isFilled && !bea.isFilled)
        bar.tap(.person(ProfileID("bea")))
        #expect(bea.isFilled)
        #expect(!ada.isFilled && !paris.isFilled)
        bar.tap(.place(Self.paris.url))
        #expect(paris.isFilled && !bea.isFilled)
        bar.tap(.place(Self.paris.url))
        #expect(!paris.isFilled)
        // The old row's 44 pt photo in a 4 pt rim of glass (the owner,
        // 2026-12-04: "plus grand, comme on avait avant").
        #expect(MapRowCell.faceSide == 44 && MapRowCell.side == 52 && MapFilterBarView.barHeight == 56)
    }

    /// The friends badge is one flattened image drawn as is: in the glass's
    /// content view a background colour and a template glyph turned black
    /// on the device (#2712).
    @Test func theFriendsBadgeIsABitmapTheGlassLeavesAlone() {
        let image = MapRowCell.badgeImage(for: UITraitCollection(userInterfaceStyle: .light))
        #expect(image.renderingMode == .alwaysOriginal)
        #expect(image.size == CGSize(width: MapRowCell.badgeSide, height: MapRowCell.badgeSide))
    }

    /// The glass materialises on a window only (#46), one per bubble.
    @Test func eachBubbleIsGlassOnAWindow() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let bar = makeBar()
        window.addSubview(bar)
        bar.layoutIfNeeded()
        let cell = try #require(bar.debugCell(of: .person(ProfileID("ada"))))
        #expect(cell.hasGlass)
        #expect(cell.stretchesWithContent, "the glass is not interactive, or the face and fill don't ride in it")
        let offWindow = MapRowCell(frame: CGRect(x: 0, y: 0, width: 44, height: 44))
        #expect(!offWindow.hasGlass)
    }

    /// A selection can't outlive its item: when it leaves the row, the map
    /// returns to everyone.
    @Test func aSelectionWhoseItemLeftReturnsToEveryone() {
        let bar = makeBar()
        var changes: [MapRowSelection?] = []
        bar.onSelectionChanged = { changes.append($0) }
        bar.tap(.place(Self.paris.url))
        bar.setContent(MapRowContent(entries: [Self.person("bea")]))
        #expect(bar.selection == nil)
        #expect(changes == [.place(Self.paris.url), nil])
    }

    /// NO JUMP: the next page is added after the items on show — the offset
    /// the finger left stays, and the scroll nearing the end asks for it.
    @Test func aNextPageKeepsTheOffset() {
        let first = MapRowContent(entries: (0..<10).map { Self.person("p\($0)") })
        let bar = makeBar(first)
        var nearEnd = 0
        bar.onNearEnd = { nearEnd += 1 }
        let scroller = bar.debugScrollView
        scroller.setContentOffset(CGPoint(x: 100, y: 0), animated: false)
        bar.layoutIfNeeded()
        #expect(nearEnd > 0, "the last items on screen ask for the next page")
        bar.setContent(MapRowContent(entries: (0..<20).map { Self.person("p\($0)") }))
        bar.layoutIfNeeded()
        #expect(scroller.contentOffset.x == 100)
        #expect(Array(bar.debugItems.prefix(10)) == first.items)
    }

    /// The long press: a person's name and handle, then Profile, the
    /// favourite's toggle and Mute; a place's name, Open Place and Remove —
    /// how favourites are managed from the row now the sheet is gone.
    @Test func theLongPressMenus() throws {
        let bar = makeBar()
        let person = try #require(bar.menu(for: .person(ProfileID("bea"))))
        #expect(person.title == "Bea\n@bea")
        #expect(person.children.map(\.title) == ["Profile", "Add to Favourites", "Mute"])
        let favorite = try #require(bar.menu(for: .person(ProfileID("ada"))))
        #expect(favorite.children.map(\.title) == ["Profile", "Remove from Favourites", "Mute"])
        let place = try #require(bar.menu(for: .place(Self.paris.url)))
        #expect(place.title == "Paris")
        #expect(place.children.map(\.title) == ["Open Place", "Remove from Favourites"])
    }

    /// The long press's toggle reaches the map with the right item.
    @Test func theLongPressTogglesTheFavourite() throws {
        let bar = makeBar()
        var toggled: [MapFavoriteItem] = []
        bar.onToggleFavorite = { toggled.append($0) }
        let menu = try #require(bar.menu(for: .person(ProfileID("ada"))))
        let remove = try #require(menu.children[1] as? UIAction)
        remove.performWithSender(nil, target: nil)
        #expect(toggled == [.person(ProfileID("ada"))])
    }
}
