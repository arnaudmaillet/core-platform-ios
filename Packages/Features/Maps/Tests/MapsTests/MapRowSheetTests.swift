import CoreModels
import Foundation
import Testing
import UIKit
@testable import Maps

/// The 🔍 sheet (#2703 §4): People and Places, searched together; add,
/// remove, reorder the favourites, mute; a tap selects.
@MainActor
struct MapRowSheetTests {
    private static func person(_ id: String, _ title: String) -> MapFavorite {
        MapFavorite(profileID: ProfileID(id), title: title, handle: id)
    }

    private static let paris = MapFavoritePlace(url: "https://example.test/place/city:paris", name: "Paris")
    private static let spain = MapFavoritePlace(url: "https://example.test/place/country:es", name: "Spain")
    private static let favorites: [MapFavoriteItem] = [
        .person(ProfileID("lena")), .place(paris), .person(ProfileID("ada")), .place(spain)
    ]
    private static let row = MapRowContent.build(
        favorites: favorites,
        profiles: [person("ada", "Ada Lovelace"), person("lena", "Lena Fischer")],
        following: [person("marcus", "Marcus Aurel"), person("lena", "Lena Fischer"), person("paula", "Paula Paris")],
        friends: [person("marcus", "Marcus Aurel")]
    )

    // MARK: - The sections

    /// People: the favourite people in the viewer's order, then everyone
    /// else; Places: the favourite places, in order.
    @Test func peopleThenPlaces() {
        let sections = MapSheetSections.make(row: Self.row, favorites: Self.favorites)
        #expect(sections.people.map(\.person.id.rawValue) == ["lena", "ada", "marcus", "paula"])
        #expect(sections.people.map(\.isFavorite) == [true, true, false, false])
        #expect(sections.favoritePeopleCount == 2)
        #expect(sections.places == [Self.paris, Self.spain])
    }

    /// One query searches both sections: names, handles, accents and case
    /// ignored, a leading "@" for a handle.
    @Test func oneSearchNarrowsBothSections() {
        let paris = MapSheetSections.make(row: Self.row, favorites: Self.favorites, query: "paris")
        #expect(paris.people.map(\.person.id.rawValue) == ["paula"])
        #expect(paris.places == [Self.paris])
        let handle = MapSheetSections.make(row: Self.row, favorites: Self.favorites, query: "@MARC")
        #expect(handle.people.map(\.person.id.rawValue) == ["marcus"])
        #expect(handle.places.isEmpty)
        #expect(MapSheetSections.matches("lovelace", "Ada Lovélace", nil))
    }

    /// A drag moves a favourite among its own kind; the other kind keeps its
    /// seats in the mixed list.
    @Test func aDragReordersOneKind() {
        let people = MapSheetSections.reordered(Self.favorites, people: true, from: 1, to: 0)
        #expect(people == [.person(ProfileID("ada")), .place(Self.paris), .person(ProfileID("lena")), .place(Self.spain)])
        let places = MapSheetSections.reordered(Self.favorites, people: false, from: 0, to: 1)
        #expect(places == [.person(ProfileID("lena")), .place(Self.spain), .person(ProfileID("ada")), .place(Self.paris)])
        #expect(MapSheetSections.reordered(Self.favorites, people: true, from: 0, to: 9) == Self.favorites)
    }

    // MARK: - The sheet

    private func makeSheet(
        written: @escaping ([MapFavoriteItem]) -> Void = { _ in },
        selected: @escaping (MapRowSelection) -> Void = { _ in },
        muted: @escaping (ProfileID) -> Void = { _ in }
    ) -> MapRowSheetViewController {
        let sheet = MapRowSheetViewController(
            row: Self.row, favorites: Self.favorites, imagePipeline: nil,
            actions: .init(setFavorites: written, select: selected, toggleMute: muted)
        )
        sheet.focusesSearchOnAppear = false
        sheet.loadViewIfNeeded()
        return sheet
    }

    @Test func theSheetListsPeopleAndPlaces() {
        let sheet = makeSheet()
        let table = sheet.tableView!
        #expect(sheet.numberOfSections(in: table) == 2)
        #expect(sheet.tableView(table, numberOfRowsInSection: 0) == 4)
        #expect(sheet.tableView(table, numberOfRowsInSection: 1) == 2)
        #expect(sheet.tableView(table, titleForHeaderInSection: 0) == "People")
        #expect(sheet.tableView(table, titleForHeaderInSection: 1) == "Places")
        sheet.search("zzz")
        #expect(sheet.tableView(table, titleForHeaderInSection: 0) == nil, "a header over no rows")
    }

    /// A tap selects the row's person or place.
    @Test func aTapSelects() {
        var selected: [MapRowSelection] = []
        let sheet = makeSheet(selected: { selected.append($0) })
        sheet.tableView(sheet.tableView, didSelectRowAt: IndexPath(row: 2, section: 0))
        sheet.tableView(sheet.tableView, didSelectRowAt: IndexPath(row: 1, section: 1))
        #expect(selected == [.person(ProfileID("marcus")), .place(Self.spain.url)])
    }

    /// The pin adds a person to the favourites (at the end) and takes one
    /// out, writing the whole list each time.
    @Test func thePinAddsAndRemoves() {
        var written: [[MapFavoriteItem]] = []
        let sheet = makeSheet(written: { written.append($0) })
        sheet.toggleFavorite(at: IndexPath(row: 2, section: 0)) // Marcus joins
        #expect(written.last == Self.favorites + [.person(ProfileID("marcus"))])
        #expect(sheet.sections.favoritePeopleCount == 3)
        sheet.toggleFavorite(at: IndexPath(row: 0, section: 1)) // Paris leaves
        #expect(written.last?.contains(.place(Self.paris)) == false)
        #expect(sheet.sections.places == [Self.spain])
    }

    /// Edit drags only the favourites, each kind within its section.
    @Test func onlyTheFavouritesMove() {
        var written: [[MapFavoriteItem]] = []
        let sheet = makeSheet(written: { written.append($0) })
        let table = sheet.tableView!
        #expect(sheet.tableView(table, canMoveRowAt: IndexPath(row: 1, section: 0)))
        #expect(!sheet.tableView(table, canMoveRowAt: IndexPath(row: 2, section: 0)), "Marcus is no favourite")
        #expect(sheet.tableView(
            table, targetIndexPathForMoveFromRowAt: IndexPath(row: 0, section: 0),
            toProposedIndexPath: IndexPath(row: 3, section: 0)
        ) == IndexPath(row: 1, section: 0), "a favourite dropped among everyone")
        sheet.move(from: IndexPath(row: 1, section: 0), to: IndexPath(row: 0, section: 0))
        #expect(written.last?.compactMap(\.profileID) == [ProfileID("ada"), ProfileID("lena")])
        sheet.search("a")
        #expect(!sheet.tableView(table, canMoveRowAt: IndexPath(row: 0, section: 0)), "no drag in a filtered list")
    }

    /// A person's trailing swipe mutes them; a place has none.
    @Test func aSwipeMutes() throws {
        var muted: [ProfileID] = []
        let sheet = makeSheet(muted: { muted.append($0) })
        let swipe = try #require(sheet.tableView(
            sheet.tableView, trailingSwipeActionsConfigurationForRowAt: IndexPath(row: 0, section: 0)
        ))
        #expect(swipe.actions.first?.title == "Mute")
        #expect(sheet.tableView(
            sheet.tableView, trailingSwipeActionsConfigurationForRowAt: IndexPath(row: 0, section: 1)
        ) == nil)
    }

    // MARK: - Opening and closing (#2703, the owner 2026-12-04)

    /// The sheet has one height, large: it never stops at medium on the way
    /// up or down.
    @Test func theSheetOnlyKnowsTheLargeDetent() throws {
        let navigation = MapRowSheetViewController.makeSheet(
            row: Self.row, favorites: Self.favorites, imagePipeline: nil, actions: .init()
        )
        let sheet = try #require(navigation.sheetPresentationController)
        #expect(sheet.detents.map(\.identifier) == [.large])
    }

    /// The field is the sheet's own, in the title's place: focused as the
    /// sheet appears (no search controller presenting itself over it), and
    /// resigned as it leaves, so the keyboard goes with the sheet.
    @Test func theFieldIsFocusedAsTheSheetAppearsAndResignedAsItLeaves() throws {
        let list = MapRowSheetViewController(
            row: Self.row, favorites: Self.favorites, imagePipeline: nil, actions: .init()
        )
        let navigation = UINavigationController(rootViewController: list)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.rootViewController = navigation
        window.makeKeyAndVisible()
        defer {
            list.searchBar.resignFirstResponder()
            window.rootViewController = nil
            window.isHidden = true
        }
        window.layoutIfNeeded()
        #expect(list.navigationItem.searchController == nil, "nothing presents itself over the sheet")
        #expect(list.navigationItem.titleView === list.searchBar)
        #expect(list.searchBar.searchTextField.isFirstResponder, "focused while the sheet appears")
        list.beginAppearanceTransition(false, animated: false)
        #expect(!list.searchBar.searchTextField.isFirstResponder, "the keyboard leaves with the sheet")
        list.endAppearanceTransition()
    }

    /// Typing in the field narrows the list as the search controller did.
    @Test func typingNarrowsTheList() {
        let sheet = makeSheet()
        sheet.searchBar.text = "paris"
        sheet.searchBar(sheet.searchBar, textDidChange: "paris")
        #expect(sheet.sections.people.map(\.person.id.rawValue) == ["paula"])
        #expect(sheet.sections.places == [Self.paris])
    }
}
