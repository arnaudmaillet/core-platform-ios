import CoreGraphics
import CoreModels
import DesignSystem
import LaunchArguments
import PostGrid
import UIKit

/// The map MVP's state on the screen (#2920): one holder, so the screen
/// keeps a single stored property for the pieces the MVP brought.
@MainActor
final class MapMVPState {
    /// Who posted what (#2925).
    var postAuthors: MapPostAuthors?
    /// Whom the viewer follows, and the friends among them (#2925): the
    /// marks' people. Kept by the follows heard.
    var people = MapKnownPeople()
    var peopleSubscription: FollowGraphSubscription?
    /// The atlas keys whose avatar the faces already hold (the scene keeps
    /// each picture once; the pixels stay in the image pipeline, #894), the
    /// ones on their way, and the ones that wear the initial instead.
    var avatarsGiven: Set<String> = []
    var avatarLoads: Set<String> = []
    var avatarInitials: Set<String> = []
    /// Which map posts the viewer has seen and watched (#2926).
    var seenPosts: MapSeenPosts?
    /// The map's visits (#2938).
    var visits: MapVisits?
    /// Whether the visit's opening faces are still to be read for #2935.
    var openingToRead = false
    /// Whether the visit is the launch's, and the touches counted at its
    /// opening (`MapFingerWatch.touches`): a touch since keeps the camera.
    var visitIsLaunch = false
    var openingTouches = 0
    /// The opening's wait for the viewer's place.
    var ownAreaWait: Task<Void, Never>?
    /// A post the map is being taken to (#3108, `showPost`).
    var postShowing = MapPostShowingState()
    /// The reader open from the map (#2926).
    var reader: MapReaderSession?
    /// Whether the viewer is 13–17 (#2926): their reader is finite.
    var isMinor: @MainActor () -> Bool = { false }
    /// Names the places at the seams (#2926, #2927).
    var areaNamer: (any MapAreaNaming)?
    /// The place's name in the bar (#3240), the rest that last asked for one
    /// and the last answered, and the edge the title stands on.
    var placeTitle = MapPlaceTitle()
    /// What the name stands on; nil: not told yet.
    var titleSide: MapSpace.Side?
    var placeAsk = 0
    var placeAnswered = 0
    /// The name on the move: its last look, its last question, and whether one
    /// is on its way.
    var placeMovedAt: TimeInterval = 0
    var placeAskedAt: TimeInterval = 0
    var isPlaceMoving = false
    var isAskingOnTheMove = false
    var barEdge: SoftBarEdgeView?
    /// The face menu (#2928): the viewer's corrections, the report and the
    /// block, the people blocked this session, the press's delegate.
    var corrections: MapFaceCorrections?
    var reporting: (any ContentReporting)?
    var blocking: (@MainActor (ProfileID) async throws -> Void)?
    var blocked: Set<ProfileID> = []
    var faceMenuPress: MapFaceMenuPress?
    /// What the face menu grows out of (#2995): a clear strip along the
    /// pressed face's edge (`MapFaceMenuAnchor`).
    var faceMenuAnchor: MapFaceMenuAnchor?
    #if DEBUG
    /// The way to the wall of media (#3244), while `-media-wall` is on.
    var mediaWall: MapMediaWallButton?
    #endif
    /// The cities and countries named on the map (#3103).
    var places = MapPlacesState()
    /// The row's stories (#2934): each person's map posts as the row knows
    /// them, the ones being asked for, and the posts the feed holds (the
    /// opened post's kind and picture, for the map's own hero).
    var storyPosts: [ProfileID: [MapAuthorPost]] = [:]
    var storyLoads: Set<ProfileID> = []
    var isOpeningStories = false
    var galleryPosts: (([PostID]) async -> [PostID: GalleryPost])?
    var heldGalleryPost: ((PostID) -> GalleryPost?)?
}

// The faces of people the viewer knows show their author (#2925): the
// authors asked for as faces show, the avatars of the people followed and
// the friends on their faces (`MapKnownPeople`), the heard face's included
// since its pill went (#2995), and VoiceOver's words for every face,
// strangers included.

extension MapsViewController {
    /// The MVP's people, once (`configureMapView`).
    func installMVPPeople() {
        guard let mapbox = canvas as? MapboxCanvas else { return }
        mapbox.faces.drawVoicePanel = { [weak self] in self?.voicePanelPicture($0) }
        mvp.postAuthors?.onChange = { [weak self] posts in
            // The faces of those posts alone (#3238).
            let markers = self?.markers(of: Set(posts)) ?? []
            self?.applyAuthorMarks(on: markers)
            self?.ringAuthorsChanged()
            // Who posted what is known: the three again, at rest (#2939).
            (self?.canvas as? MapboxCanvas)?.topThreeFactsChanged()
            self?.applyTextTiles(on: markers)
            (self?.canvas as? MapboxCanvas)?.accessibility.setNeedsRebuild()
        }
        mapbox.faceWords = { [weak self] marker, isHeard in self?.spokenWords(for: marker, isHeard: isHeard) }
        // A fair top three (#2939): each post's author, age and friend.
        mapbox.topThreeFacts = { [weak self] post in self?.topThreeFacts(of: post) ?? PlacementTopThree.Facts() }
        // Whom the viewer knows: the graph, then the follows heard.
        mvp.peopleSubscription = followEvents?.subscribeOnMain { [weak self] change in
            self?.mvp.people.heard(change)
            self?.peopleChanged()
        }
        let source = rowPeople
        Task { [weak self] in
            guard let graph = await source.followGraph() else { return }
            self?.mvp.people.read(graph)
            self?.peopleChanged()
        }
        #if DEBUG
        installStoriesDemo()
        installHeroLiveDemo()
        mapbox.startHeardTextIfAsked(isText: { [weak mapbox] id in
            (mapbox?.store.entry(id)?.marker as? MapAnnotation)?.pin.isText == true
        }, shown: { [weak self, weak mapbox] id in
            guard let delay = LaunchArgument.mapHeardTextOpen.doubleValue(),
                  let marker = mapbox?.store.entry(id)?.marker else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { self?.openAnnotation(marker, thumbnail: nil) }
        })
        #endif
    }

    /// `markers` were drawn for the first time: the authors of every post are
    /// asked for (once each), and these faces wear the ones known (#3238: a
    /// few come at each frame, and the others wear theirs).
    func peopleMarkersShown(_ markers: [any MapMarker]) {
        guard let authors = mvp.postAuthors else { return }
        authors.want(displayed.values.compactMap { ($0 as? MapAnnotation)?.pin.postID })
        applyAuthorMarks(on: markers)
        applyTextTiles(on: markers)
    }

    /// The displayed markers of `posts`, `-maps-mock-density`'s copies too.
    private func markers(of posts: Set<PostID>) -> [any MapMarker] {
        displayed.values.filter { marker in
            guard let pin = (marker as? MapAnnotation)?.pin else { return false }
            return posts.contains(MapPostAuthors.base(of: pin.postID))
        }
    }

    /// Whom the viewer knows changed: the marks and VoiceOver's words
    /// follow.
    private func peopleChanged() {
        applyAuthorMarks()
        (canvas as? MapboxCanvas)?.accessibility.setNeedsRebuild()
    }

    /// Every displayed face of someone the viewer knows wears their mark
    /// (`MapFaceAuthorMark`); a stranger's, none.
    func applyAuthorMarks() { applyAuthorMarks(on: displayed.values) }

    /// The same, for `markers` alone.
    private func applyAuthorMarks(on markers: some Sequence<any MapMarker>) {
        guard let mapbox = canvas as? MapboxCanvas, let authors = mvp.postAuthors else { return }
        for marker in markers {
            guard let annotation = marker as? MapAnnotation else { continue }
            guard let author = authors.author(of: annotation.pin.postID),
                  mvp.people.relation(of: author.profileID) != nil else {
                mapbox.setAuthorMark(nil, picture: nil, for: marker)
                continue
            }
            let key = author.avatarKey
            if mvp.avatarsGiven.contains(key) {
                mapbox.setAuthorMark(MapFaceAuthorMark(key: key), picture: nil, for: marker)
                continue
            }
            guard let picture = avatarPicture(for: author) else { continue }
            mvp.avatarsGiven.insert(key)
            mapbox.setAuthorMark(MapFaceAuthorMark(key: key), picture: picture, for: marker)
        }
    }

    /// `author`'s avatar for the atlas, or nil while it loads (the marks are
    /// applied again once it has).
    private func avatarPicture(for author: MapPostAuthor) -> CGImage? {
        let key = author.avatarKey
        guard let url = author.avatarURL, !mvp.avatarInitials.contains(key) else {
            return MapFaceAuthorMark.initialPicture(author.initial)
        }
        if let cached = imagePipeline.cachedImage(for: url, size: .avatar)?.cgImage { return cached }
        guard mvp.avatarLoads.insert(key).inserted else { return nil }
        Task { [weak self, imagePipeline] in
            let image = try? await imagePipeline.image(for: url, size: .avatar)
            guard let self else { return }
            mvp.avatarLoads.remove(key)
            if image?.cgImage == nil { mvp.avatarInitials.insert(key) }
            applyAuthorMarks()
        }
        return nil
    }

    // MARK: - The heard face

    /// The heard face changed (#2769): its post is seen (#2926).
    func heardFaceChanged() {
        if let post = ((canvas as? MapboxCanvas)?.heardMarker as? MapAnnotation)?.pin.postID {
            mvp.seenPosts?.markSeen(post)
        }
    }

    /// What the top three's pick knows of `post` (#2939): its author, how
    /// long ago it was posted, and whether a friend did. Nothing while its
    /// author is not known.
    func topThreeFacts(of post: PostID, now: Date = Date()) -> PlacementTopThree.Facts {
        guard let author = mvp.postAuthors?.author(of: post) else { return PlacementTopThree.Facts() }
        return PlacementTopThree.Facts(
            author: author.profileID.rawValue, age: author.publishedAt.map { now.timeIntervalSince($0) },
            isFriend: mvp.people.relation(of: author.profileID) == .friend
        )
    }

    // MARK: - VoiceOver

    /// What VoiceOver says for a face (#2925), strangers' included: who, a
    /// friend or followed, when, what, where, new or not, playing or not.
    /// Nil while its author is not known: the face's words are today's.
    func spokenWords(for marker: any MapMarker, isHeard: Bool) -> String? {
        guard let annotation = marker as? MapAnnotation,
              let author = mvp.postAuthors?.author(of: annotation.pin.postID) else { return nil }
        let now = Date()
        return MapFacesAccessibility.spokenLabel(
            name: author.firstName, relation: mvp.people.relation(of: author.profileID),
            age: author.publishedAt.map { TimeText.string($0, as: .spokenAge, now: now) },
            kind: annotation.pin.kind, lines: (canvas as? MapboxCanvas)?.shownTileWords(for: marker),
            // The place in the reticle is read with its count (#3103).
            place: isCounted(marker) ? nil : annotation.pin.place?.name,
            isNew: MapFacesAccessibility.isNew(publishedAt: author.publishedAt, now: now),
            isHeard: isHeard
        )
    }
}
