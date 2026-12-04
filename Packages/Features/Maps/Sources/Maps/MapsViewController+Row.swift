import CoreModels
import CoreNavigation
import DesignSystem
import LocalStore
import MapsInterface
import UIKit

// The map's one row (#2703): its people and places, its single selection, its
// long-press verbs and its 🔍 sheet. The row draws; the map decides.
extension MapsViewController {
    /// How long the row waits before asking for its people again after a
    /// failed read, and how many times.
    static let rowRetryDelay: TimeInterval = 5
    static let rowRetryLimit = 3

    /// Wires the row's callbacks (`configureFilterBar`).
    func configureRow() {
        filterBar.imagePipeline = imagePipeline
        filterBar.onSelectionChanged = { [weak self] selection in self?.rowSelectionChanged(selection) }
        filterBar.onSearchTapped = { [weak self] in self?.presentRowSheet() }
        filterBar.onOpenProfile = { [weak self] favorite in self?.openProfile(favorite) }
        filterBar.onOpenPlace = { [weak self] place in self?.openPlace(place) }
        filterBar.onToggleFavorite = { [weak self] item in self?.favorites.toggle(item) }
        filterBar.onToggleMute = { [weak self] id in self?.mutedPeople.toggleMute(id) }
        filterBar.isMuted = { [weak self] id in self?.mutedPeople.isMuted(id) ?? false }
    }

    // MARK: - Content

    /// The row's last people on the first frame (#1776): no network. The
    /// read that follows (`loadRow`) revalidates them in place. Never after a
    /// viewer change: that path goes straight to the network.
    func restoreRow() {
        guard isMember(), let peopleCache else { return }
        let profiles = peopleCache.people(.favorites) ?? []
        let following = peopleCache.people(.following) ?? []
        let friends = peopleCache.people(.friends) ?? []
        guard !(profiles.isEmpty && following.isEmpty && friends.isEmpty && favorites.places.isEmpty) else { return }
        filterBar.setContent(MapRowContent.build(
            favorites: favorites.items, profiles: profiles, following: following, friends: friends,
            lastActive: rowLastActive
        ))
    }

    /// Reads the row: the favourites as the store holds them, the favourite
    /// people's identities, and everyone the viewer follows — all three in
    /// flight together. A guest has no people and no favourites.
    ///
    /// ⚠️ A FAILURE IS NOT "NO ONE" (#1767): the row on show stays, and asks
    /// again a little later, a few times.
    func loadRow() {
        rowTask?.cancel()
        guard isMember() else {
            filterBar.setContent(.empty)
            return
        }
        let repository = favoritesRepository
        let items = favorites.items
        let ids = items.compactMap(\.profileID)
        let writer = peopleCache?.viewer
        let authorPosts = authorPosts
        rowTask = Task { [weak self] in
            async let hydrated = repository.profiles(for: ids)
            async let following = repository.followingIfReachable()
            async let friends = repository.friends()
            let (profiles, followingList, friendsList) = await (hydrated, following, friends)
            guard let self, !Task.isCancelled else { return }
            guard let followingList else {
                guard rowRetries < Self.rowRetryLimit else { return }
                rowRetries += 1
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.rowRetryDelay) { [weak self] in
                    self?.loadRow()
                }
                return
            }
            rowRetries = 0
            // Most active on the map first (#2703): each person's latest
            // geotagged post, the mock's until backend#999.
            let everyone = (profiles + followingList + friendsList).map(\.profileID)
            let lastActive = await authorPosts.latestPosts(by: everyone)
            guard !Task.isCancelled else { return }
            rowLastActive = lastActive
            filterBar.setContent(MapRowContent.build(
                favorites: items, profiles: profiles, following: followingList, friends: friendsList,
                lastActive: rowLastActive
            ))
            peopleCache?.store(profiles, in: .favorites, as: writer)
            peopleCache?.store(followingList, in: .following, as: writer)
            peopleCache?.store(friendsList, in: .friends, as: writer)
        }
    }

    // MARK: - Selection

    /// The row's selection changed (a tap, or the sheet): the map's query
    /// follows it. A person's posts, or — a place, or nothing — everyone's.
    ///
    /// The camera follows (#2703 §3): a person's most active group unless 3
    /// of their posts are in view already, a place at the street; a person
    /// with no post on the map is refused with a toast. Deselecting leaves
    /// the camera where it is. See `MapSelectionFollower`.
    func rowSelectionChanged(_ selection: MapRowSelection?) {
        selectionFollower.follow(selection)
    }

    /// Selects as a tap would, with the callback: the sheet's rows and QA.
    func selectInRow(_ selection: MapRowSelection?) {
        filterBar.setSelection(selection)
        rowSelectionChanged(selection)
    }

    // MARK: - Destinations

    /// The 🔍: everyone the row knows, People and Places, searched together.
    func presentRowSheet() {
        let sheet = MapRowSheetViewController.makeSheet(
            row: filterBar.content,
            favorites: favorites.items,
            imagePipeline: imagePipeline,
            actions: MapRowSheetViewController.Actions(
                setFavorites: { [weak self] items in self?.favorites.setItems(items) },
                select: { [weak self] selection in self?.selectInRow(selection) },
                openProfile: { [weak self] favorite in self?.openProfile(favorite) },
                openPlace: { [weak self] place in self?.openPlace(place) },
                toggleMute: { [weak self] id in self?.mutedPeople.toggleMute(id) },
                isMuted: { [weak self] id in self?.mutedPeople.isMuted(id) ?? false }
            )
        )
        present(sheet, animated: true)
    }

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
        openPlace(link)
    }

    /// What the row shows of a person the viewer follows, for the
    /// destination it opens (#1860): name, handle and face.
    static func stub(of favorite: MapFavorite) -> ProfileIdentityStub {
        ProfileIdentityStub(
            handle: favorite.handle, displayName: favorite.title, isFollowing: true, avatarURL: favorite.avatarURL
        )
    }
}
