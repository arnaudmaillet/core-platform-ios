import CoreModels
import Foundation
import MapsInterface
import Testing
@testable import Profile
@testable import ProfileData

/// THE MAP FAVOURITE'S TWO RULES (#2703: one list, a favourite or not).
///
/// Who may be a map favourite (only someone the viewer follows) and what the
/// row then says. Both are decided in `ProfileViewModel`, deliberately: the rule
/// is a product decision about relationships, not a drawing concern, and a
/// header that re-derived it from `FollowButton` would be a second copy of it
/// to keep in step.

/// The subject of every test here: someone the viewer may or may not follow.
private let subject = UserProfile(
    id: ProfileID("prof-7"),
    handle: "lena",
    displayName: "Lena Fischer",
    bio: "",
    avatarURL: nil,
    websiteURL: nil,
    isVerified: false,
    followerCount: .exact(12),
    followingCount: .exact(9),
    reactionCount: .exact(3)
)

/// Answers the identity and the relationship, and accepts a follow toggle —
/// everything the pin button's rule depends on and nothing else. A third copy
/// of this shape in the suite, matching what `ProfileViewModelTests` and
/// `ProfileGalleryTests` each keep private: the stubs differ in exactly the
/// dimension each suite is about, and sharing one would mean a stub that
/// answers questions its callers do not ask.
private actor StubProvider: ProfileProviding {
    private var relationship: ProfileRelationship

    init(relationship: ProfileRelationship) {
        self.relationship = relationship
    }

    func currentUserProfile() async throws -> UserProfile { subject }
    func profile(id: ProfileID) async throws -> UserProfile { subject }
    func relationship(for profileID: ProfileID) async throws -> ProfileRelationship { relationship }

    func setFollowing(_ following: Bool, for profileID: ProfileID) async throws {
        relationship = .other(isFollowing: following, isBlocked: false)
    }

    func setBlocked(_ blocked: Bool, for profileID: ProfileID) async throws {}
    func blockAccount(behind profileID: ProfileID) async throws -> [ProfileID] { [] }

    func updateCurrentUserProfile(
        displayName: String, bio: String, website: String, links: [ProfileLink]
    ) async throws -> UserProfile { subject }

    func changeHandle(_ newHandle: String) async throws -> UserProfile { subject }
}

@MainActor
struct ProfileMapPinTests {
    /// Records what it was asked and what it was told, so a test can assert on
    /// the WRITE rather than only on the row that caused it.
    private actor StubFavorites: MapProfileFavoriting {
        private var favorites: Set<ProfileID>
        private(set) var writes: [(favorite: Bool, id: ProfileID)] = []

        init(favorites: Set<ProfileID> = []) {
            self.favorites = favorites
        }

        func isFavorite(_ id: ProfileID) async -> Bool { favorites.contains(id) }

        func setFavorite(_ favorite: Bool, for id: ProfileID) async {
            writes.append((favorite, id))
            if favorite { favorites.insert(id) } else { favorites.remove(id) }
        }
    }

    private func makeViewModel(
        relationship: ProfileRelationship,
        favorites: (any MapProfileFavoriting)?
    ) -> ProfileViewModel {
        ProfileViewModel(
            repository: StubProvider(relationship: relationship),
            mapFavorites: favorites,
            source: .profile(subject.id)
        )
    }

    private func settle(until condition: @escaping @MainActor () -> Bool = { false }) async {
        await settle(untilAsync: condition)
    }

    /// The same poll for a condition that has to ASK an actor — a write landed
    /// on the stub, say. Polled rather than slept for the reason
    /// `ProfileViewModelTests` documents: a fixed sleep is a wall-clock bet
    /// that a loaded machine loses, and suites here run in parallel.
    /// ⚠️ `@MainActor`, WRITTEN OUT (#3208): a plain check passed on to an
    /// async parameter runs off the main actor, and read the test's array
    /// while the main actor grew it.
    private func settle(untilAsync condition: @escaping @MainActor () async -> Bool) async {
        for _ in 0..<60 {
            await Task.yield()
            if await condition() { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    // MARK: - Who gets the row

    @Test("A followed profile can be a map favourite")
    func followedProfileOffersTheRow() async {
        let viewModel = makeViewModel(
            relationship: .other(isFollowing: true, isBlocked: false), favorites: StubFavorites()
        )
        viewModel.viewDidLoad()
        await settle { viewModel.mapPinButton != .hidden }

        #expect(viewModel.mapPinButton == .shown(isFavorite: false))
        #expect(viewModel.mapPinButton.isFavorited == false)
    }

    /// The rule the feature exists to enforce: the map's favourites are a
    /// shortcut through the people you keep up with, so a stranger's profile
    /// offers no row at all.
    @Test("A profile the viewer does not follow offers nothing")
    func unfollowedProfileHidesTheRow() async {
        let viewModel = makeViewModel(
            relationship: .other(isFollowing: false, isBlocked: false), favorites: StubFavorites()
        )
        viewModel.viewDidLoad()
        await settle()

        #expect(viewModel.mapPinButton == .hidden)
    }

    @Test("Your own profile offers nothing — you cannot follow yourself")
    func ownProfileHidesTheRow() async {
        let viewModel = makeViewModel(relationship: .me, favorites: StubFavorites())
        viewModel.viewDidLoad()
        await settle()

        #expect(viewModel.mapPinButton == .hidden)
    }

    /// An app wired without Maps must not show a row that cannot act.
    @Test("No favourites, no row")
    func noServiceMeansNoRow() async {
        let viewModel = makeViewModel(
            relationship: .other(isFollowing: true, isBlocked: false), favorites: nil
        )
        viewModel.viewDidLoad()
        await settle()

        #expect(viewModel.mapPinButton == .hidden)
    }

    /// The row must not arrive wearing a guess.
    @Test("Nothing is shown before the answer is known")
    func theRowWaitsForItsState() {
        let viewModel = makeViewModel(
            relationship: .other(isFollowing: true, isBlocked: false), favorites: StubFavorites()
        )
        #expect(viewModel.mapPinButton == .hidden)
    }

    // MARK: - Adding and removing

    /// One row, one toggle: added, then removed, each written once.
    @Test("The row adds, then removes")
    func theRowTogglesTheFavourite() async {
        let favorites = StubFavorites()
        let viewModel = makeViewModel(
            relationship: .other(isFollowing: true, isMutual: true, isBlocked: false), favorites: favorites
        )
        viewModel.viewDidLoad()
        await settle { viewModel.mapPinButton != .hidden }

        viewModel.toggleMapFavorite()
        #expect(viewModel.mapPinButton == .shown(isFavorite: true))
        viewModel.toggleMapFavorite()
        #expect(viewModel.mapPinButton == .shown(isFavorite: false))

        await settle(untilAsync: { await favorites.writes.count == 2 })
        #expect(await favorites.writes.map(\.favorite) == [true, false])
        #expect(await favorites.writes.allSatisfy { $0.id == subject.id })
    }

    /// A favourite reads as one when the screen opens.
    @Test("A favourite reads as one")
    func aFavouriteReadsAsOne() async {
        let viewModel = makeViewModel(
            relationship: .other(isFollowing: true, isBlocked: false),
            favorites: StubFavorites(favorites: [subject.id])
        )
        viewModel.viewDidLoad()
        await settle { viewModel.mapPinButton != .hidden }

        #expect(viewModel.mapPinButton == .shown(isFavorite: true))
    }

    /// A hidden row is not a silent one waiting to be pressed.
    @Test("A tap with no row writes nothing")
    func tappingWhileHiddenIsANoOp() async {
        let favorites = StubFavorites()
        let viewModel = makeViewModel(
            relationship: .other(isFollowing: false, isBlocked: false), favorites: favorites
        )
        viewModel.viewDidLoad()
        await settle()

        viewModel.toggleMapFavorite()
        viewModel.setMapFavorite(true)
        await settle()

        #expect(await favorites.writes.isEmpty)
        #expect(viewModel.mapPinButton == .hidden)
    }

    // MARK: - Following and unfollowing

    /// Following someone reveals the row without a reload — the relationship
    /// and the row move together, including through the optimistic flip.
    @Test("Following reveals the row; unfollowing hides it again")
    func theRowFollowsTheRelationship() async {
        let viewModel = makeViewModel(
            relationship: .other(isFollowing: false, isBlocked: false), favorites: StubFavorites()
        )
        viewModel.viewDidLoad()
        await settle()
        #expect(viewModel.mapPinButton == .hidden, "precondition: a stranger")

        viewModel.toggleFollow()
        await settle { viewModel.mapPinButton != .hidden }
        #expect(viewModel.mapPinButton == .shown(isFavorite: false))

        viewModel.toggleFollow()
        await settle { viewModel.mapPinButton == .hidden }
        #expect(viewModel.mapPinButton == .hidden)
    }

    /// ⚠️ Unfollowing hides the row; it must NOT unfavourite. The list is the
    /// viewer's, and quietly editing it because a relationship changed is the
    /// kind of loss nobody can explain afterwards.
    @Test("Unfollowing does not unfavourite")
    func unfollowingLeavesTheFavouriteAlone() async {
        let favorites = StubFavorites(favorites: [subject.id])
        let viewModel = makeViewModel(
            relationship: .other(isFollowing: true, isBlocked: false), favorites: favorites
        )
        viewModel.viewDidLoad()
        await settle { viewModel.mapPinButton.isFavorited }

        viewModel.toggleFollow()
        await settle { viewModel.mapPinButton == .hidden }

        #expect(await favorites.writes.isEmpty, "an unfollow wrote to the favourites")
        #expect(await favorites.isFavorite(subject.id), "the favourite was removed")
    }
}
