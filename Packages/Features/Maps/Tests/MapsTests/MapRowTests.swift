import CoreModels
import DesignSystem
import Foundation
import Testing
import UIKit
@testable import Maps

/// The map's ONE row (#2703): `[🔍][favourites][separator][everyone]`, round
/// people and square places, and a single selection — a tap selects, a tap on
/// another switches, a second tap returns to everyone.
@MainActor
struct MapRowTests {
    private static func person(_ id: String, _ title: String? = nil) -> MapFavorite {
        MapFavorite(profileID: ProfileID(id), title: title ?? id.capitalized, handle: id)
    }

    private static let paris = MapFavoritePlace(url: "https://example.test/place/city:paris", name: "Paris")

    // MARK: - The content

    /// THE ORDER: the search, the favourites in the viewer's order (people
    /// and places mixed), the separator, then everyone else the viewer
    /// follows — and nobody twice.
    @Test func theRowIsSearchFavouritesSeparatorEveryone() {
        let content = MapRowContent.build(
            favorites: [.person(ProfileID("lena")), .place(Self.paris), .person(ProfileID("ada"))],
            profiles: [Self.person("ada"), Self.person("lena")],
            following: [Self.person("zoe"), Self.person("lena"), Self.person("bea")],
            friends: [Self.person("zoe")]
        )
        #expect(content.items == [
            .search,
            .favoritePerson(ProfileID("lena")), .favoritePlace(Self.paris.url), .favoritePerson(ProfileID("ada")),
            .separator,
            .person(ProfileID("bea")), .person(ProfileID("zoe"))
        ])
        #expect(content.person(ProfileID("zoe"))?.isFriend == true, "a mutual wears the friends glyph")
        #expect(content.person(ProfileID("bea"))?.isFriend == false, "a one-way follow wears nothing")
    }

    /// A fresh install: no favourites, so no separator — the row starts
    /// with everyone.
    @Test func noFavouritesNoSeparator() {
        let content = MapRowContent.build(
            favorites: [], profiles: [], following: [Self.person("ada")], friends: []
        )
        #expect(content.items == [.search, .person(ProfileID("ada"))])
        #expect(MapRowContent.empty.items == [.search])
    }

    /// The most active on the map first (latest geotagged post), then the
    /// rest alphabetically.
    @Test func everyoneIsMostActiveFirstThenAlphabetical() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let content = MapRowContent.build(
            favorites: [], profiles: [],
            following: ["dan", "bea", "cal", "ana"].map { Self.person($0) },
            friends: [],
            lastActive: [ProfileID("cal"): now, ProfileID("dan"): now.addingTimeInterval(-60)]
        )
        #expect(content.everyone.map(\.id.rawValue) == ["cal", "dan", "ana", "bea"])
    }

    /// A favourite whose profile could not be read is left out rather than
    /// drawn faceless; a friend the following list missed is still there.
    @Test func anUnreadFavouriteIsLeftOut() {
        let content = MapRowContent.build(
            favorites: [.person(ProfileID("ghost"))], profiles: [],
            following: [], friends: [Self.person("ada")]
        )
        #expect(content.items == [.search, .person(ProfileID("ada"))])
    }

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

    private func makeBar() -> MapFilterBarView {
        let bar = MapFilterBarView()
        bar.frame = CGRect(x: 0, y: 0, width: 402, height: MapFilterBarView.barHeight)
        bar.setContent(MapRowContent.build(
            favorites: [.person(ProfileID("ada")), .place(Self.paris)],
            profiles: [Self.person("ada")],
            following: [Self.person("bea"), Self.person("ada")],
            friends: [Self.person("bea")]
        ))
        bar.layoutIfNeeded()
        return bar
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
            bar.tap(.favoritePlace(Self.paris.url))
            now += 1
            bar.tap(.favoritePlace(Self.paris.url))
        }
        #expect(changes == [.person(ProfileID("bea")), .place(Self.paris.url), nil])
        #expect(bar.selection == nil)
        #expect(recorder.played == [.tick, .tick, .tick], "\(recorder.played)")
    }

    /// The 🔍 opens the sheet and selects nothing.
    @Test func theSearchOpensTheSheet() {
        let bar = makeBar()
        var opened = 0
        var changes = 0
        bar.onSearchTapped = { opened += 1 }
        bar.onSelectionChanged = { _ in changes += 1 }
        bar.tap(.search)
        #expect(opened == 1)
        #expect(changes == 0)
    }

    /// A favourite wears the thin ring, the selection the thicker one, and
    /// someone merely followed none.
    @Test func theRingsSayFavouriteAndSelected() {
        let bar = makeBar()
        #expect(bar.debugRingWidth(of: .favoritePerson(ProfileID("ada"))) == MapRowCell.favoriteRing)
        #expect(bar.debugRingWidth(of: .favoritePlace(Self.paris.url)) == MapRowCell.favoriteRing)
        #expect(bar.debugRingWidth(of: .person(ProfileID("bea"))) == 0)
        bar.tap(.person(ProfileID("bea")))
        #expect(bar.debugRingWidth(of: .person(ProfileID("bea"))) == MapRowCell.selectedRing)
    }

    /// A selection can't outlive its item: when it leaves the row, the map
    /// returns to everyone.
    @Test func aSelectionWhoseItemLeftReturnsToEveryone() {
        let bar = makeBar()
        var changes: [MapRowSelection?] = []
        bar.onSelectionChanged = { changes.append($0) }
        bar.tap(.favoritePlace(Self.paris.url))
        bar.setContent(MapRowContent.build(
            favorites: [], profiles: [], following: [Self.person("bea")], friends: []
        ))
        #expect(bar.selection == nil)
        #expect(changes == [.place(Self.paris.url), nil])
    }

    /// The long press: a person's name and handle, then Profile, the
    /// favourite's toggle and Mute; a place's name, Open Place and Remove.
    @Test func theLongPressMenus() throws {
        let bar = makeBar()
        let person = try #require(bar.menu(for: .person(ProfileID("bea"))))
        #expect(person.title == "Bea\n@bea")
        #expect(person.children.map(\.title) == ["Profile", "Add to Favourites", "Mute"])
        let favorite = try #require(bar.menu(for: .favoritePerson(ProfileID("ada"))))
        #expect(favorite.children.map(\.title) == ["Profile", "Remove from Favourites", "Mute"])
        let place = try #require(bar.menu(for: .favoritePlace(Self.paris.url)))
        #expect(place.title == "Paris")
        #expect(place.children.map(\.title) == ["Open Place", "Remove from Favourites"])
        #expect(bar.menu(for: .search) == nil)
    }
}
