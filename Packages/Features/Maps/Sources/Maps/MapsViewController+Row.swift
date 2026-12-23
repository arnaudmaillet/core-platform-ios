import CoreModels
import CoreNavigation
import DesignSystem
import MapsInterface
import UIKit

// The map's one row (#2703, #2712): its people and places, its single
// selection and its long-press verbs. The row draws, the feed keeps it filled
// and in step (`MapRowFeed`), the map decides.
extension MapsViewController {
    /// Wires the row's callbacks (`configureFilterBar`).
    func configureRow() {
        filterBar.imagePipeline = imagePipeline
        filterBar.onSelectionChanged = { [weak self] selection in
            // A person's tap that selects (#2935's count).
            if case .person(let person) = selection { self?.usageRowTapped(person) }
            self?.rowSelectionChanged(selection)
        }
        filterBar.onNearEnd = { [weak self] in _ = self?.rowFeed.loadMore() }
        filterBar.onOpenProfile = { [weak self] favorite in self?.openProfile(favorite) }
        filterBar.onOpenPlace = { [weak self] place in self?.openPlace(place) }
        filterBar.onToggleFavorite = { [weak self] item in self?.favorites.toggle(item) }
        filterBar.onToggleMute = { [weak self] id in self?.mutedPeople.toggleMute(id) }
        filterBar.isMuted = { [weak self] id in self?.mutedPeople.isMuted(id) ?? false }
        // A chip of the folded row flies to its posts (#2813).
        filterBar.onChip = { [weak self] chip in self?.selectionFollower.fly(to: chip.posts) }
        // A ringed face's tap plays their posts, like Stories (#2934).
        filterBar.onPlay = { [weak self] person in self?.playStories(of: person) }
    }

    /// A person's posts landed (#2813): the folded row's chips. Their ring
    /// empties as the viewer watches (#2934), not as the row folds.
    func rowLanded(_ selection: MapRowSelection, posts: [MapAuthorPost]) {
        filterBar.setChips(MapRowChips.make(posts, place: MapRowChips.country(of:)), for: selection)
    }

    /// The feed behind the row: the source's pages, the favourites, the
    /// follows heard anywhere in the app (#2712).
    func makeRowFeed() -> MapRowFeed {
        let feed = MapRowFeed(
            source: rowPeople,
            favorites: { [favorites] in favorites.items },
            followEvents: followEvents,
            cache: peopleCache,
            isMember: isMember
        )
        feed.onChange = { [weak self] content in
            self?.filterBar.setContent(content)
            // The friends' rings on the faces' marks (#2925).
            self?.applyAuthorMarks()
            // The rings' share: each person's posts (#2934).
            self?.storiesRowChanged(content)
        }
        // The rings (#2813): a person whose latest map post is newer than the
        // last time the viewer saw their posts.
        if let seenPeople { feed.seenAt = { seenPeople.seenAt($0) } }
        // Only what is new since the last visit (#2922).
        if let seenPeople { feed.lastVisit = seenPeople.startVisit() }
        // The rings empty as the viewer watches (#2934).
        feed.ringLeft = { [weak self] person in self?.storyRingLeft(person) }
        return feed
    }

    // MARK: - Content

    /// The row's last people on the first frame (#1776): no network. The
    /// read that follows (`loadRow`) revalidates them in place. Never after a
    /// viewer change: that path goes straight to the network.
    func restoreRow() {
        rowFeed.restore()
    }

    /// Reads the row's first page and the favourites' faces.
    func loadRow() {
        rowFeed.reload()
    }

    // MARK: - Selection

    /// The row's selection changed (a tap): the map's query follows it. A
    /// person's posts, or — a place, or nothing — everyone's.
    ///
    /// The camera follows (#2703 §3): a person's most active group unless 3
    /// of their posts are in view already, a place at the street; a person
    /// with no post on the map is refused with a toast. Deselecting flies
    /// back to the camera from before the selection, unless the viewer moved
    /// the map meanwhile (#2712 §4). See `MapSelectionFollower`.
    func rowSelectionChanged(_ selection: MapRowSelection?) {
        selectionFollower.follow(selection)
    }

    /// Selects as a tap would, with the callback: the search's "View on
    /// map" (#2713, `focusOnMap`) and QA.
    func selectInRow(_ selection: MapRowSelection?) {
        filterBar.setSelection(selection)
        rowSelectionChanged(selection)
    }

    // MARK: - Destinations

    /// A person's profile. Maps stays navigation-agnostic (the tab
    /// coordinator owns routing), so this hands the shell an id plus the
    /// identity it already has on screen — the destination renders its
    /// header from the stub instead of flashing empty while it loads.
    func openProfile(_ favorite: MapFavorite) {
        openProfile(favorite.profileID, Self.stub(of: favorite))
    }

    /// A favourite place's page, through the app's route.
    func openPlace(_ place: MapFavoritePlace) {
        guard let url = URL(string: place.url), let link = PlaceLink(url: url) else { return }
        openPlace(link, nil)
    }

    /// What the row shows of a person the viewer follows, for the
    /// destination it opens (#1860): name, handle and face.
    static func stub(of favorite: MapFavorite) -> ProfileIdentityStub {
        ProfileIdentityStub(
            handle: favorite.handle, displayName: favorite.title, isFollowing: true, avatarURL: favorite.avatarURL
        )
    }
}

// The search's "View on map" (#2713): what a tap on the person in the row
// does. One outside the row is followed all the same, nothing lit in it.
extension MapsViewController: MapPersonFocusing {
    func focusOnMap(_ person: ProfileID) {
        selectInRow(.person(person))
    }
}

// The blur at the screen's foot rises behind the row (#2947):
// the first names under the faces sit on it, and it fades out through the
// faces — the map above stays sharp, the letters stay thin (no stroke, the
// names' 2 pt halo as before). It tracks the row: its rest (#2875), the tab bar's reveal, the
// fold (#2813), the hero fades; a screen pushed from the map is standard.
extension MapsViewController: BottomEdgeDeclaring {
    /// How far above the row's top the blur reaches. UIKit sizes the soft
    /// effect to the row itself (153 pt on the iPhone 18 Pro simulator, its
    /// fade through the faces); these 32 pt stretch the fade higher (165
    /// pt), toward the faces' tops — the full strength stays under the
    /// names either way (`BottomEdgeBlurView`, "Behind a view"). To be
    /// tuned on device.
    static let rowEdgeMargin: CGFloat = 32

    var bottomEdge: ScreenBottomEdge {
        guard navigationController?.viewControllers.first === self else { return .standard }
        return .behind(filterBar, margin: Self.rowEdgeMargin)
    }
}
