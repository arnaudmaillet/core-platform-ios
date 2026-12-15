import CoreModels
import DesignSystem
import FeedInterface
import LaunchArguments
import PostGrid
import Transitions
import UIKit

// The people row plays like Stories (#2934, `-map-mvp`): a tap on a face
// that wears the ring plays that person's new posts in the reader opened
// from the map (#2926's session, `MapReaderSession.stories`), the hero
// growing out of the face; then the next person in the row with something
// new, "→ Tom" at the seam, until nobody has anything new — a rebound. The
// ring empties as the viewer watches. A face without the ring selects, as
// the row always did: the map sorts on that person. The close comes home
// to the face of the person in front, in the row; the map is left as it
// was (the owner 2026-12-14: opened from the row, back to the row).

extension MapsViewController {
    // MARK: - The row's posts

    /// The row changed: each person's map posts are asked for once, for the
    /// rings' share (`MapRowStories.ringLeft`). Nothing with the flag off.
    func storiesRowChanged(_ content: MapRowContent) {
        guard MapFlags.mvp else { return }
        for entry in content.entries {
            guard case .person(let person) = entry else { continue }
            loadStoryPosts(person.id)
        }
    }

    /// Asks for `person`'s map posts, unless known or on their way.
    private func loadStoryPosts(_ person: ProfileID) {
        guard mvp.storyPosts[person] == nil, mvp.storyLoads.insert(person).inserted else { return }
        let source = authorPosts
        Task { [weak self] in
            let posts = await source.posts(by: person)
            guard let self else { return }
            mvp.storyLoads.remove(person)
            mvp.storyPosts[person] = posts
            rowFeed.seenChanged()
        }
    }

    /// When "new" starts for `person`: the later of the last visit and the
    /// last time their posts were seen — the row's ring's rule (#2922).
    func storySince(_ person: ProfileID) -> Date {
        max(seenPeople?.seenAt(person) ?? .distantPast, rowFeed.lastVisit ?? .distantPast)
    }

    /// Whether `post` was ever watched in a reader.
    func storyWatched(_ post: PostID) -> Bool {
        mvp.seenPosts?.wasWatched(post, within: .greatestFiniteMagnitude) == true
    }

    /// How much of `person`'s ring is left; nil while their posts are not
    /// known, or nothing is new.
    func storyRingLeft(_ person: ProfileID) -> Double? {
        guard let posts = mvp.storyPosts[person] else { return nil }
        return MapRowStories.ringLeft(posts, since: storySince(person), watched: { storyWatched($0) })
    }

    /// What `person` still has to play; nil while not known.
    private func storyPlayable(_ person: ProfileID) -> [MapAuthorPost]? {
        mvp.storyPosts[person].map { posts in
            MapRowStories.playable(posts, since: storySince(person), watched: { storyWatched($0) })
        }
    }

    // MARK: - The tap

    /// A tap on `person`'s face: their posts play. One opening at a time.
    func playStories(of person: ProfileID) {
        guard MapFlags.mvp, !mvp.isOpeningStories, openGate.canOpen else { return }
        usageRowTapped(person)
        mvp.isOpeningStories = true
        Task { [weak self] in
            await self?.openStories(of: person)
            self?.mvp.isOpeningStories = false
        }
    }

    /// The row's people in order, as the queue names them.
    private func storyRow() -> [MapRowStoryQueue.Person] {
        filterBar.content.entries.compactMap { entry in
            guard case .person(let person) = entry else { return nil }
            let name = MapPostAuthor.firstName(name: person.favorite.title, handle: person.favorite.handle)
            return MapRowStoryQueue.Person(id: person.id, firstName: name)
        }
    }

    private func openStories(of person: ProfileID) async {
        let posts: [MapAuthorPost]
        if let known = mvp.storyPosts[person] {
            posts = known
        } else {
            posts = await authorPosts.posts(by: person)
            mvp.storyPosts[person] = posts
        }
        let row = storyRow()
        let playable = MapRowStories.playable(posts, since: storySince(person), watched: { storyWatched($0) })
        guard let me = row.first(where: { $0.id == person }),
              let queue = MapRowStoryQueue(tapped: me, posts: playable, row: row),
              let session = MapReaderSession(stories: queue, isMinor: mvp.isMinor()) else {
            // The ring was older than what is left to play: the row's own
            // choice, as a face without the ring.
            rowFeed.seenChanged()
            filterBar.choose(.person(person), ticks: false)
            return
        }
        let ids = queue.firstPage
        // The opened post as the feed holds it: whether it flies, and the
        // picture the card dissolves into.
        var opened = mvp.heldGalleryPost?(session.opened)
        if opened == nil, let load = mvp.galleryPosts { opened = await load([session.opened])[session.opened] }
        guard view.window != nil, navigationController?.topViewController === self else { return }
        mvp.reader = session
        let presentation = MapMarkerPresentation(
            face: queue.isText ? .text : .media, reducesMotion: HeroMotionPolicy.prefersNativePush
        )
        if let opened, opened.kind != .text, presentation == .hero, navigationController != nil {
            // The map's own hero, as a face tap (#2934): the row face is only
            // another end of the same flight.
            presentSnapFeed(postIDs: ids, from: .rowFace(person), thumbnail: nil, pagePicture: opened.thumbnailURL)
        } else {
            // Words, Reduce Motion or no model to fly: the platform's slide,
            // the same reader.
            pushPlainSnapFeed(ids, self, nil, queue.isText ? .text : .media, readerOnward())
            attachReader(to: navigationController?.topViewController)
        }
        if session.screen == nil { mvp.reader = nil }
        #if DEBUG
        print("MAPMVP stories open person=\(person.rawValue) posts=\(ids.count) first=\(session.opened.rawValue)")
        #endif
    }

    /// The person whose post is in front, else the one tapped.
    private func storyFace(_ session: MapReaderSession) -> ProfileID? {
        guard let stories = session.stories else { return nil }
        let post = session.front ?? session.opened
        return stories.item(of: post)?.person ?? stories.item(of: session.opened)?.person
    }

    /// Where a close comes home (#2934): the row face of the person in
    /// front — the door the reader was opened from, kept on show under it
    /// (`storiesRowFollowsUnderReader`). Off the row's view (the row folded,
    /// or the face scrolled away by hand) the card fades
    /// (`MapPinZoomSource.zoomSourceIsOnScreen`).
    func storiesLanding(_ session: MapReaderSession) -> MapHeroAnchor? {
        guard let person = storyFace(session) else { return nil }
        filterBar.revealFace(of: person)
        return .rowFace(person)
    }

    // MARK: - Playing

    /// The next posts: the person being played, then the next with
    /// something new — their posts asked for when the row has not yet; nil
    /// at the end, which rebounds.
    func storiesNext(_ session: MapReaderSession) async -> [PostID]? {
        guard var queue = session.stories else { return nil }
        var batch = queue.next(count: Self.readerBatch, playable: { storyPlayable($0) })
        session.stories = queue
        while batch.isEmpty, let waiting = queue.waitingFor {
            let posts = await authorPosts.posts(by: waiting)
            guard mvp.reader === session else { return nil }
            mvp.storyPosts[waiting] = posts
            queue = session.stories ?? queue
            batch = queue.next(count: Self.readerBatch, playable: { storyPlayable($0) })
            session.stories = queue
        }
        guard !batch.isEmpty else {
            readerEnded(session)
            return nil
        }
        return batch
    }

    /// `post` is in front: the seam's "→ Tom" on a new person's first post,
    /// and their ring shortens — gone once all is watched.
    func storiesShows(_ post: PostID, in session: MapReaderSession) {
        guard let queue = session.stories, let item = queue.item(of: post) else { return }
        if let title = queue.seams[post] { session.title?.show(title) }
        if storyRingLeft(item.person) == 0 {
            seenPeople?.markSeen(item.person)
            usageStoryEmptied(item.person)
        }
        rowFeed.seenChanged()
        storiesRowFollowsUnderReader(session)
    }

    // MARK: - The row under the reader

    /// The row keeps the face of the person in front on show while the
    /// reader covers it (#2934): after a seam ("→ Tom") the close comes
    /// home to Tom's face, already where it stands. Only while the map is
    /// off the screen — the opening's flight landed (`viewDidDisappear`) —
    /// so the row never visibly scrolls. The map itself never changes
    /// under the reader.
    func storiesRowFollowsUnderReader(_ session: MapReaderSession) {
        guard MapFlags.mvp, mvp.reader === session, viewIfLoaded?.window == nil,
              let person = storyFace(session) else { return }
        filterBar.revealFace(of: person)
    }

    // MARK: - The close

    /// Back on the map: the hero came home to the row face, the map as
    /// the viewer left it — no fold, no camera move (#2934).
    func storiesDidClose(_ session: MapReaderSession) {
        usageStoryClosed()
        filterBar.concealFace(of: nil)
        #if DEBUG
        let last = session.front ?? session.served.first
        print("MAPMVP stories close last=\(last?.rawValue ?? "-") person=\(storyFace(session)?.rawValue ?? "-")")
        #endif
    }
}

#if DEBUG
extension MapsViewController {
    /// `-maps-play-row [delay]`: the stories played, closed and the row
    /// unfolded on a schedule, for the captures (#2934).
    func installStoriesDemo() {
        guard MapFlags.mvp, LaunchArgument.mapsPlayRow.isPassed() else { return }
        let delay = LaunchArgument.mapsPlayRow.doubleValue() ?? 8
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            let ringed = filterBar.content.entries.compactMap { entry -> ProfileID? in
                guard case .person(let person) = entry, person.hasUnseen else { return nil }
                return person.id
            }
            guard let first = ringed.first else { return print("MAPMVP stories demo: nobody with a ring") }
            playStories(of: first)
            DispatchQueue.main.asyncAfter(deadline: .now() + 7) { [weak self] in
                guard let self, let nav = navigationController else { return }
                nav.popToViewController(self, animated: true)
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.selectInRow(nil) }
            }
        }
    }
}
#endif
