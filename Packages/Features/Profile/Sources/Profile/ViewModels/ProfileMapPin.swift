import MapsInterface
import ProfileData

/// What the map pin asks of its view model (#2522): the profile, the follow
/// state the pin is offered under, and where its button goes.
@MainActor
protocol ProfileMapPinHost: AnyObject {
    var profile: UserProfile? { get }
    var followButton: ProfileViewModel.FollowButton { get }
    var onMapPinButtonChange: ((ProfileViewModel.MapPinButton) -> Void)? { get }
}

/// The map favourite, out of `ProfileViewModel` (#2522): whether the profile
/// is one of the map's favourites, its read and its write. The view model
/// tells it when the subject or the follow moves; the button goes out through
/// the view model's `onMapPinButtonChange`.
///
/// ⚠️ YES OR NO SINCE #2703: the map's three people rails (dock, Following,
/// Friends) merged into one favourites list, so the profile's menu row adds
/// or removes, and there is no checklist left to keep.
@MainActor
final class ProfileMapPin {
    typealias MapPinButton = ProfileViewModel.MapPinButton

    private unowned let host: any ProfileMapPinHost
    /// See `ProfileViewModel.mapFavorites`.
    private let mapFavorites: (any MapProfileFavoriting)?

    init(host: any ProfileMapPinHost, mapFavorites: (any MapProfileFavoriting)?) {
        self.host = host
        self.mapFavorites = mapFavorites
    }

    public private(set) var mapPinButton: MapPinButton = .hidden {
        didSet {
            guard mapPinButton != oldValue else { return }
            host.onMapPinButtonChange?(mapPinButton)
        }
    }
    /// Whether the list last said this profile is a favourite (or an
    /// optimistic tap set it); `nil` until it has been asked.
    ///
    /// Optional so the row is not shown wearing a guess. Kept apart from
    /// `mapPinButton` so the answer survives the row being hidden and shown
    /// again — unfollowing does NOT unfavourite, by product decision, and
    /// re-following should not have to ask again.
    private var isMapFavorite: Bool?
    /// Supersedes an in-flight read when the subject changes, so a slow answer
    /// about the previous profile cannot land on this one.
    private var mapPinReadTask: Task<Void, Never>?

    /// Another person on screen (the profile's `didSet`): the list is asked
    /// again.
    func subjectChanged() {
        isMapFavorite = nil
        refreshMapPinButton()
        loadMapPinState()
    }

    /// Adds the profile to the map's favourites, or takes it out — what the
    /// menu's one row does.
    public func toggleMapFavorite() {
        guard case .shown(let isFavorite) = mapPinButton else { return }
        setMapFavorite(!isFavorite)
    }

    /// Puts this profile in the favourites or takes it out.
    ///
    /// Optimistic, and deliberately without a rollback: the destination is a
    /// local list (`MapFavoritesStore`), so there is no server to disagree —
    /// the write cannot fail in a way the viewer could act on.
    public func setMapFavorite(_ favorite: Bool) {
        guard mapPinButton != .hidden, let mapFavorites, let profile = host.profile else { return }
        isMapFavorite = favorite
        refreshMapPinButton()
        Task { await mapFavorites.setFavorite(favorite, for: profile.id) }
    }

    /// Re-reads the favourite for the current subject. Called whenever the
    /// subject or the relationship changes — a profile the viewer does not
    /// follow is never asked about, so a stranger's profile costs nothing.
    func loadMapPinState() {
        mapPinReadTask?.cancel()
        guard let mapFavorites, let profile = host.profile, host.followButton == .following else { return }
        let id = profile.id
        mapPinReadTask = Task { [weak self] in
            let isFavorite = await mapFavorites.isFavorite(id)
            guard !Task.isCancelled, let self, host.profile?.id == id else { return }
            self.isMapFavorite = isFavorite
            self.refreshMapPinButton()
        }
    }

    /// Whether the pin's answer is in: not offered at all, or offered with
    /// its state read. False only while a followed profile's answer is still
    /// being asked for — the row would otherwise arrive after the screen is
    /// up.
    public var isMapPinSettled: Bool {
        !(mapFavorites != nil && host.profile != nil && host.followButton == .following && isMapFavorite == nil)
    }

    /// The visibility rule, in one place: only a followed profile can be a
    /// map favourite, and only when there is somewhere to keep them.
    func refreshMapPinButton() {
        guard mapFavorites != nil, host.profile != nil, host.followButton == .following,
              let isMapFavorite else {
            mapPinButton = .hidden
            return
        }
        mapPinButton = .shown(isFavorite: isMapFavorite)
    }
}
