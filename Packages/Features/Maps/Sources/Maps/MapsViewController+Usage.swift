import CoreModels
import FeedInterface
import QuartzCore
import UIKit

// The map's usage measure on its screen (#2935). The hooks stay thin: each says what happened, the recorder
// the builder handed in (`MapUsageRecording`) decides what is kept — with
// the analytics consent, aggregates only for 13–17, nothing in Release.
//
// A session runs while the map's tab is in front and the app active; a
// reader opened from the map is part of it. It ends on another tab, a pop
// of a pushed map, or the app in the background.

/// What the screen tracks for the measure between two events.
@MainActor
final class MapUsageScreen {
    struct Reader {
        var posts: Set<PostID> = []
        var front: PostID?
        var since: TimeInterval
        var lastFull = false
    }

    var recorder: any MapUsageRecording = MapUsageOff()
    var isSessionOpen = false
    /// The heard post and the time the map showed it, paused while covered.
    var heard = MapUsageHeardClock<PostID>()
    var reader: Reader?
    /// The row's stories (#2934): the person tapped, and whether their ring
    /// emptied.
    var storyPerson: ProfileID?
    var storyFull = false
    var openingAsk = 0
}

extension MapsViewController {
    /// How long after a session's start its faces are read; once more if none.
    static let usageOpeningDelays: [TimeInterval] = [2, 4]

    /// The events' dimensions now.
    private var usageDimensions: MapUsageDimensions {
        MapUsageDimensions(
            teen: mvp.isMinor(), dark: traitCollection.userInterfaceStyle == .dark,
            appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        )
    }

    func usageRecord(_ event: MapUsageEvent) {
        usage.recorder.record(event, dimensions: usageDimensions)
    }

    /// The canvas's events go to the recorder (`configureMapView`).
    func installUsage() {
        (canvas as? MapboxCanvas)?.onUsage = { [weak self] event in self?.usageRecord(event) }
    }

    // MARK: - The session

    func usageSessionStart() {
        guard !usage.isSessionOpen else { return }
        usage.isSessionOpen = true
        // Back after a while: a new visit (#2938).
        beginVisitIfAway()
        // A new visit, a new trail of steps (#2924).
        (canvas as? MapboxCanvas)?.snappedNav.startTrail()
        usageRecord(.sessionStarted)
        // The faces at a visit's opening, once a visit (#2938): a tab's or
        // a glance's return shows the same map, and counted it as repeated.
        guard mvp.openingToRead else { return }
        mvp.openingToRead = false
        usage.openingAsk += 1
        usageReadOpening(ask: usage.openingAsk, delays: Self.usageOpeningDelays)
    }

    /// The faces on screen as the session opened.
    private func usageReadOpening(ask: Int, delays: [TimeInterval]) {
        guard let delay = delays.first else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, usage.isSessionOpen, ask == usage.openingAsk else { return }
            let faces = (canvas as? MapboxCanvas)?.usagePostsOnScreen ?? []
            guard !faces.isEmpty else { return usageReadOpening(ask: ask, delays: Array(delays.dropFirst())) }
            usageRecord(.opening(faces: faces))
        }
    }

    func usageSessionEnd() {
        guard usage.isSessionOpen else { return }
        usageHeard(nil)
        // When the map left the viewer, and where (#2938).
        visitLeft()
        usage.isSessionOpen = false
        usage.openingAsk += 1
        usageRecord(.sessionEnded)
    }

    /// The map went off screen (`viewDidDisappear`): the session ends unless
    /// its own stack, still on screen, holds it under a reader or a page it
    /// opened.
    func usageDidDisappear() {
        let stack = navigationController
        let stillHere = stack.map { $0.viewControllers.contains(self) && $0.view.window != nil } ?? false
        guard !stillHere else { return }
        usageSessionEnd()
    }

    /// The app is back: a session again, if the map is in front.
    func usageForeground() {
        guard (navigationController?.view ?? view).window != nil else { return }
        usageSessionStart()
    }

    // MARK: - Watching

    /// The heard face changed (#2769): the post heard before, and for how
    /// long.
    func usageHeardChanged() {
        usageHeard(((canvas as? MapboxCanvas)?.heardMarker as? MapAnnotation)?.pin.postID)
    }

    private func usageHeard(_ post: PostID?) {
        guard let ended = usage.heard.change(to: post, at: CACurrentMediaTime()) else { return }
        usageRecord(.heard(post: ended.post.rawValue, seconds: ended.seconds))
        // Heard for the next openings (#2938).
        visitHeard(ended.post, seconds: ended.seconds)
    }

    /// The map is covered — a reader, the stories, a sheet, the app inactive
    /// — or seen again (`refreshHeardFace`, `usageReaderOpened`): the heard
    /// post's clock pauses or resumes, so a covered map hears nothing.
    func usageMapCovered(_ covered: Bool) {
        usage.heard.cover(covered, at: CACurrentMediaTime())
    }

    /// A face tapped: the heard post opened, when it is the one.
    func usageTapped(_ marker: any MapMarker) {
        guard let post = (marker as? MapAnnotation)?.pin.postID, post == usage.heard.post else { return }
        usageRecord(.heardOpened(post: post.rawValue))
    }

    /// A reader opened from the map (`attachReader`): its
    /// posts counted as they come in front.
    func usageReaderOpened(_ reader: UIViewController?) {
        // The reader covers the map: no post is heard on it meanwhile.
        usageMapCovered(true)
        var count = MapUsageScreen.Reader(since: CACurrentMediaTime())
        let opened = mvp.reader?.opened ?? (reader as? any SnapFeedSettleReporting)?.settledPostID
        if let opened {
            count.posts.insert(opened)
            count.front = opened
        }
        usage.reader = count
        (reader as? any SnapFeedActivePostReporting)?.onActivePostChange = { [weak self] post in
            self?.usageReaderShows(post)
        }
    }

    func usageReaderShows(_ post: PostID) {
        guard var reader = usage.reader, reader.front != post else { return }
        let now = CACurrentMediaTime()
        if reader.front != nil { reader.lastFull = now - reader.since >= MapUsageFold.fullWatch }
        reader.posts.insert(post)
        reader.front = post
        reader.since = now
        usage.reader = reader
    }

    /// Back on the map (`viewDidAppear`): the reader's count.
    func usageReaderClosed() {
        guard let reader = usage.reader else { return }
        usage.reader = nil
        let lastFull = reader.front != nil && CACurrentMediaTime() - reader.since >= MapUsageFold.fullWatch
        usageRecord(.readerClosed(posts: max(1, reader.posts.count), lastFull: lastFull))
    }

    /// A seam crossed (#2927): on the map or in a reader.
    func usageSeam() {
        usageRecord(.seamCrossed)
    }

    // MARK: - The row

    /// A person's face tapped in the row: ringed when it wore the ring.
    func usageRowTapped(_ person: ProfileID) {
        let ringed = filterBar.content.entries.contains { entry in
            guard case .person(let one) = entry, one.id == person else { return false }
            return one.hasUnseen && one.ringLeft > 0
        }
        usage.storyPerson = person
        usage.storyFull = false
        usageRecord(.rowTapped(ringed: ringed))
    }

    /// `person`'s ring emptied in the stories (#2934).
    func usageStoryEmptied(_ person: ProfileID) {
        if person == usage.storyPerson { usage.storyFull = true }
    }

    /// The stories closed: whether the tapped person's new posts were all
    /// shown.
    func usageStoryClosed() {
        guard usage.storyPerson != nil else { return }
        usageRecord(.storyEnded(fullWatch: usage.storyFull))
        usage.storyPerson = nil
        usage.storyFull = false
    }
}
