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
    /// The heard post's pill (#2925), its motion with the swipe and the
    /// steps (#2948), its ride, and the post it names.
    var heardPill: MapHeardPillView?
    var pillPlacement: DispatchWorkItem?
    var pillMotion = MapHeardPillMotion()
    let pillRider = MapHeardPillRider()
    var pillPostID: PostID?
    /// The face the pill names at rest, and during a step the face it goes
    /// to — its post once its words are known — and whether it stands on
    /// that one now (#2948).
    var pillFaceID: String?
    var pillTarget: (id: String, post: PostID?)?
    var pillOnTarget = false
    /// The map's move for the pill's menu while it runs (#2948,
    /// `MapHeardMenuLift`): the calm camera's token.
    var menuLift: Int?
    /// When the pill last landed from such a rise: the menu opening then
    /// takes no second one.
    var menuLiftedAt: CFTimeInterval = -.infinity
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
    /// The reader open from the map (#2926).
    var reader: MapReaderSession?
    /// Whether the viewer is 13–17 (#2926): their reader is finite.
    var isMinor: @MainActor () -> Bool = { false }
    /// Names the places at the seams (#2926, #2927).
    var areaNamer: (any MapAreaNaming)?
    /// The map's seams (#2927): where it last rested, its title, its clock.
    var mapArea: MapArea?
    var mapClock = MapSeamClock()
    var mapSeamTitle: MapSeamTitleView?
    var mapSeamDue: DispatchWorkItem?
    var seamAsk = 0
    /// The face menu (#2928): the viewer's corrections, the report and the
    /// block, the people blocked this session, the press's delegate.
    var corrections: MapFaceCorrections?
    var reporting: (any ContentReporting)?
    var blocking: (@MainActor (ProfileID) async throws -> Void)?
    var blocked: Set<ProfileID> = []
    var faceMenuPress: MapFaceMenuPress?
    /// A face pressed long that is not heard yet (#2928): the map steps to
    /// it, and its menu opens out of the pill once the pill names it.
    var pendingFaceMenu: (id: String, until: Date)?
    /// The row's stories (#2934): each person's map posts as the row knows
    /// them, the ones being asked for, and the posts the feed holds (the
    /// opened post's kind and picture, for the map's own hero).
    var storyPosts: [ProfileID: [MapAuthorPost]] = [:]
    var storyLoads: Set<ProfileID> = []
    var isOpeningStories = false
    var galleryPosts: (([PostID]) async -> [PostID: GalleryPost])?
    var heldGalleryPost: ((PostID) -> GalleryPost?)?
}

// The faces of people the viewer knows show their author, and the heard
// post gets one pill (#2925): the authors asked for as faces
// show, the avatars of the people followed and the friends on their faces
// (`MapKnownPeople`), every heard post's pill over its face at rest, and
// VoiceOver's words for every face, strangers included.

extension MapsViewController {
    /// The MVP's people, once (`configureMapView`).
    func installMVPPeople() {
        guard let mapbox = canvas as? MapboxCanvas else { return }
        mvp.postAuthors?.onChange = { [weak self] _ in
            self?.applyAuthorMarks()
            // Who posted what is known: the three again, at rest (#2939).
            (self?.canvas as? MapboxCanvas)?.topThreeFactsChanged()
            self?.applyTextTiles()
            self?.placeHeardPillSoon()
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
        let pill = MapHeardPillView()
        pill.alpha = 0
        pill.isHidden = true
        pill.onOpenPost = { [weak self] in self?.openHeardPost() }
        pill.onOpenProfile = { [weak self] in self?.openHeardAuthor() }
        view.insertSubview(pill, belowSubview: barsStack)
        mvp.heardPill = pill
        wireHeardPillMotion()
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

    /// Markers were drawn: their authors are asked for, and worn.
    func peopleMarkersShown() {
        guard let authors = mvp.postAuthors else { return }
        authors.want(displayed.values.compactMap { ($0 as? MapAnnotation)?.pin.postID })
        applyAuthorMarks()
        applyTextTiles()
    }

    /// Whom the viewer knows changed: the marks, the pill and VoiceOver's
    /// words follow.
    private func peopleChanged() {
        applyAuthorMarks()
        placeHeardPillSoon()
        (canvas as? MapboxCanvas)?.accessibility.setNeedsRebuild()
    }

    /// Every displayed face of someone the viewer knows wears their mark
    /// (`MapFaceAuthorMark`); a stranger's, none.
    func applyAuthorMarks() {
        guard let mapbox = canvas as? MapboxCanvas, let authors = mvp.postAuthors else { return }
        for marker in displayed.values {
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

    // MARK: - The heard pill

    /// The pill goes while the map moves: the face it names moves with it.
    func hideHeardPill() {
        // The map moves for the pill's menu, or a step's glide carries it
        // (#2948): the pill rides its face.
        guard !mvp.pillMotion.isMoving else { return }
        mvp.pillPlacement?.cancel()
        mvp.pillRider.stop()
        playPill(mvp.pillMotion.hide())
    }

    /// The heard face changed (#2769): its post is seen (#2926), and the pill
    /// follows it.
    func heardFaceChanged() {
        if let post = ((canvas as? MapboxCanvas)?.heardMarker as? MapAnnotation)?.pin.postID {
            mvp.seenPosts?.markSeen(post)
        }
        placeHeardPillSoon()
    }

    /// The pill comes back under the heard face once the faces have settled.
    func placeHeardPillSoon() {
        mvp.pillPlacement?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.placeHeardPill() }
        mvp.pillPlacement = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.pillSettle, execute: work)
    }

    /// How long the faces' springs get before the pill reads their frame.
    static let pillSettle: TimeInterval = 0.45

    /// The heard face at rest (#2948): the pill arrives under it with its
    /// person's words already in it — from nothing — or, another post heard
    /// while it stood, leaves first and then arrives: never a swap of words
    /// in place, never a jump. (A step carries it on its own ride.)
    private func placeHeardPill() {
        guard let pill = mvp.heardPill else { return }
        guard !isRegionTransitioning, let mapbox = canvas as? MapboxCanvas, let marker = mapbox.heardMarker,
              let content = pillContent(for: marker), let face = mapbox.markerFrame(for: marker) else {
            return hideHeardPill()
        }
        let post = (marker as? MapAnnotation)?.pin.postID
        let move = mvp.pillMotion.landed(sameFace: post == mvp.pillPostID)
        switch move {
        case .leave:
            return playPill(move) { [weak self] in self?.placeHeardPill() }
        case .arrive:
            mvp.pillPostID = post
            mvp.pillFaceID = mapbox.store.id(of: marker)
            dressHeardPill(pill, content, marker: marker, face: face)
            playPill(move)
        default:
            guard mvp.pillMotion.phase == .rest else { return }
            // The same post, still: its words may age; its face may have moved.
            mvp.pillFaceID = mapbox.store.id(of: marker)
            dressHeardPill(pill, content, marker: marker, face: face)
            mvp.pillRider.hold(for: Self.pillHold) { [weak self] progress in self?.ridePill(progress: progress) }
            // A face pressed long and stepped to: named now, its menu opens.
            openPendingFaceMenu()
        }
    }

    /// The pill's words, menu and size for `marker`'s post; placed over its
    /// `face` when it is not shown (it arrives there). Never wider than the
    /// face it names, once heard (#2982, r23): its words truncate, so the
    /// NW and NE satellites keep their seats beside it.
    func dressHeardPill(
        _ pill: MapHeardPillView, _ content: MapHeardPillView.Content, marker: any MapMarker, face: CGRect?
    ) {
        pill.show(content, pipeline: imagePipeline)
        MinuteClock.shared.follow(self) // its age stays alive (`timeDidTick`)
        if let annotation = marker as? MapAnnotation { pill.menu = faceMenu(for: annotation, anchor: pill.surface) }
        #if DEBUG
        print("MAPMVP pill \(content.name) \(MapHeardPillView.detail(age: content.age, reason: content.reason))")
        #endif
        let mapbox = canvas as? MapboxCanvas
        let faceWidth = mapbox.flatMap { map in
            map.store.id(of: marker).map { 2 * map.heardFaceHalves(of: $0).width }
        }
        let limit = Self.pillWidthLimit(screen: view.bounds.width - 2 * Spacing.lg, face: faceWidth)
        let width = pill.fittingWidth(limit: limit)
        pill.bounds = CGRect(x: 0, y: 0, width: width, height: MapHeardPillView.height)
        // No satellite sits on the pill (#2982, r22): it stands over every
        // heard face, so its last size holds while it comes and goes.
        mapbox?.faces.setHeardPill(pill.bounds.size)
        if let face, pill.isHidden || pill.alpha < 0.01 {
            pill.transform = .identity
            standPill(pill, by: face)
        }
    }

    /// The widest the pill grows: the screen's margins, and never wider
    /// than the heard face it names (#2982, r23: its words truncate, so the
    /// NW and NE satellites keep their seats beside it). Pure.
    nonisolated static func pillWidthLimit(screen: CGFloat, face: CGFloat?) -> CGFloat {
        guard let face, face > 0 else { return screen }
        return min(screen, face)
    }

    /// Where the pill stands: centred over the face, 8 pt above it — or
    /// under it where the top bar would cover it (#2982, r23) — and inside
    /// the side margins. Never on the face. Pure.
    /// The rule is the placement's (`PlacementSatellites.pillFrame`, #2982):
    /// no satellite is seated on the pill.
    nonisolated static func pillFrame(face: CGRect, size: CGSize, bounds: CGRect, insets: UIEdgeInsets) -> CGRect {
        let free = CGRect(
            x: insets.left, y: insets.top, width: bounds.width - insets.left - insets.right,
            height: bounds.height - insets.top - insets.bottom
        )
        return PlacementSatellites.pillFrame(over: face, size: size, free: free)
    }

    /// What the pill says for `marker`'s post: nil while its author is not
    /// known.
    func pillContent(for marker: any MapMarker) -> MapHeardPillView.Content? {
        guard let marker = marker as? MapAnnotation,
              let author = mvp.postAuthors?.author(of: marker.pin.postID) else { return nil }
        let now = Date()
        return MapHeardPillView.Content(
            name: author.firstName, avatarURL: author.avatarURL,
            age: author.publishedAt.map { TimeText.string($0, as: .age, now: now) },
            reason: heardReason(for: marker.pin, author: author, now: now),
            spokenAge: author.publishedAt.map { TimeText.spoken($0, as: .age, now: now) }
        )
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

    /// Why `pin` plays (`MapHeardReason`).
    func heardReason(for pin: MapPin, author: MapPostAuthor, now: Date) -> MapHeardReason {
        MapHeardReason.of(
            relation: mvp.people.relation(of: author.profileID), publishedAt: author.publishedAt,
            isSeen: mvp.seenPosts?.isSeen(pin.postID) == true, now: now
        )
    }

    private func openHeardPost() {
        guard let marker = (canvas as? MapboxCanvas)?.heardMarker else { return }
        openAnnotation(marker, thumbnail: canvas.markerCard(for: marker)?.imageView.image)
    }

    private func openHeardAuthor() {
        guard let marker = (canvas as? MapboxCanvas)?.heardMarker as? MapAnnotation,
              let author = mvp.postAuthors?.author(of: marker.pin.postID) else { return }
        openProfile(author.profileID, nil)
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
            place: annotation.pin.place?.name,
            isNew: MapHeardReason.isNew(publishedAt: author.publishedAt, isSeen: false, now: now),
            isHeard: isHeard
        )
    }
}
