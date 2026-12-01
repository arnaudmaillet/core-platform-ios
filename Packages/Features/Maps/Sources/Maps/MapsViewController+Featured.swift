import CoreModels
import DesignSystem
import LaunchArguments
import PostGrid
import UIKit

/// The featured post (the text bubble, #2203, the owner, 2026-11-09; any post
/// since #2610, the owner, 2026-11-29): the marker nearest the map's centre
/// opens a bubble round it with its author and its words — a text post — or,
/// a media post, grows half again with no bubble (the owner's device check,
/// 2026-11-29): a photo's or a carousel's picture, a video's clip playing
/// live in it (`MapFeaturedPlayback`), the map's only player. See
/// `MapTextBubbleView` and `MapFeaturedHalo`.
///
/// - **Which post.** The markers standing in the map's open part (between
///   the top of the screen and the bottom bars), text and media alike — one
///   slot for every post — the nearest to that part's centre, with a little
///   give, so two markers at almost the same distance do not take turns as
///   the map drifts (`MapCentrePick`). A group counts as the post its face
///   shows — a city's or a country's too (the owner, 2026-11-09), with the
///   same bubble. A locked country's media marker is a teaser, never
///   featured: its post is not the viewer's to watch.
/// - **When.** While the map moves SLOWLY, live (#2621, the owner,
///   2026-11-29: the preview follows the map): below a speed, or with a
///   finger held on it a moment, the pick follows the map with a wider give
///   and a short dwell, so neighbours do not take turns
///   (`MapsViewController+LivePick`, `MapLivePick`). A fast pan, a fling or a
///   pinch picks nothing new: the open preview stays, riding with its marker,
///   its clip holding its frame, and folds only once its marker leaves the
///   open part; a glide slowing down picks again as it crosses the speed.
///   Once the map RESTS, a moment after (`MapCentrePick`, the owner,
///   2026-11-09) — and as markers arrive on a resting map — as before.
/// - **Its words.** From what the feed already holds, else asked for — the
///   featured post and its nearest neighbours together, so a small pan
///   lands on words in hand. The bubble opens once they are.
/// - **A tap** anywhere on the bubble is its marker's: it opens the post — a
///   media post's hero leaving from the grown marker, live (`presentSnapFeed`).
extension MapsViewController {
    /// How many of the nearest posts' words are asked for at once.
    static let featuredLookahead = 6

    // MARK: - Choosing the post

    /// The map's open part, in the map's space: under the top of the screen,
    /// above the bottom bars.
    var featuredOpenRect: CGRect {
        let top = view.safeAreaInsets.top
        let bottom = barsStack.window == nil
            ? mapView.bounds.maxY - view.safeAreaInsets.bottom
            : barsStack.convert(barsStack.bounds, to: mapView).minY
        return CGRect(x: 0, y: top, width: mapView.bounds.width, height: max(0, bottom - top))
    }

    /// The post a marker shows — a single marker's, or a group's face, a
    /// city's or a country's included — of any type.
    static func featuredPin(of annotation: any MapMarker) -> MapPin? {
        switch annotation {
        case let single as MapAnnotation: single.pin
        case let group as MapComputedCluster: group.representative
        default: nil
        }
    }

    /// The markers in the open part, with their post and where they stand —
    /// on the packed faces, the faces where they are drawn, never a dot
    /// (`MapCanvas.pickPoint`, #2629).
    ///
    /// ⚠️ ONLY THE MARKERS THE MAP KEEPS (`displayed`). A departing marker
    /// stays on the map for its pop-out, and the pick after a query took it
    /// — it is still the nearest — featured it again: its bubble left with
    /// it a moment later, its clip still playing off the map.
    func featuredCandidates() -> [(annotation: any MapMarker, pin: MapPin, point: CGPoint)] {
        let open = featuredOpenRect
        let kept = Set(displayed.values.map { ObjectIdentifier($0) })
        return canvas.markers(in: canvas.visibleRect).compactMap { annotation in
            guard kept.contains(ObjectIdentifier(annotation)),
                  let pin = Self.featuredPin(of: annotation),
                  pin.isText || isInUnlockedCountry(pin),
                  let point = canvas.pickPoint(for: annotation) else { return nil }
            return open.contains(point) ? (annotation, pin, point) : nil
        }
    }

    /// Whether two markers are the same object.
    static func same(_ lhs: (any MapMarker)?, _ rhs: (any MapMarker)?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil): true
        case let (left?, right?): left === right
        default: false
        }
    }

    /// The marker nearest the open part's centre is featured.
    func updateFeatured(animated: Bool) {
        guard !isGuestLocked else { return feature(nil, animated: animated) }
        let candidates = featuredCandidates()
        let open = featuredOpenRect
        let centre = CGPoint(x: open.midX, y: open.midY)
        let current = featured.flatMap(Self.featuredPin(of:))?.postID
        let picked = MapCentrePick.pick(
            candidates: candidates.map { ($0.pin.postID, $0.point) }, centre: centre, current: current
        )
        feature(candidates.first { $0.pin.postID == picked }?.annotation, animated: animated)
        prefetchFeaturedPosts(around: centre, among: candidates)
    }

    /// `annotation`'s marker is featured (nil: none is); the one that was
    /// folds its bubble away, its clip stopping.
    func feature(_ annotation: (any MapMarker)?, animated: Bool) {
        let before = featured
        #if DEBUG
        if LaunchArgument.mapIconHudLog.isPassed(), !Self.same(before, annotation) {
            print("MAPFEATURED \(annotation.flatMap(Self.featuredPin(of:))?.postID.rawValue ?? "none") "
                  + "was=\(before.flatMap(Self.featuredPin(of:))?.postID.rawValue ?? "none")")
        }
        #endif
        guard !Self.same(before, annotation) else {
            // The same marker: its words may have arrived since, and its clip
            // plays on now that the map rests.
            if let annotation { showBubble(on: annotation, animated: animated) }
            return
        }
        featuredPlayback.stop()
        featured = annotation
        canvas.setFeaturedMarker(annotation)
        if let before { featuringMarker(before)?.setFeatured(false, animated: animated) }
        guard let annotation else { return }
        let marker = featuringMarker(annotation)
        marker?.setFeatured(true, animated: animated)
        // A grown marker has no bubble to say which post it speaks for.
        marker?.featuredHalo.grownPostID = Self.featuredPin(of: annotation)?.postID
        showBubble(on: annotation, animated: animated)
    }

    /// The view featuring `annotation`, while it has one.
    private func featuringMarker(_ annotation: any MapMarker) -> (any MapFeaturingMarker)? {
        canvas.featuredView(for: annotation)
    }

    /// A text post's bubble with its author and words, once they are in hand
    /// (asked for otherwise; the bubble opens then); a media post's clip, at
    /// rest, once its post says it is a video.
    private func showBubble(on annotation: any MapMarker, animated: Bool) {
        guard let pin = Self.featuredPin(of: annotation) else { return }
        guard let post = featuredPost(pin.postID) else { return loadFeaturedPosts([pin.postID]) }
        guard let marker = featuringMarker(annotation) else { return }
        if pin.isText {
            // The marker's own read of a showcase's card stands in for a post
            // read without one (#2216).
            marker.setBubble(.of(post, pinEmbed: pin.embed), animated: animated)
        } else {
            updateFeaturedAspect(animated: animated)
        }
        // Its view going back to the pool stops its clip.
        marker.featuredHalo.onRetire = { [weak self] in self?.featuredPlayback.stop() }
        refreshFeaturedPlayback()
    }

    /// The grown marker takes its media's shape — known late (the clip's
    /// size once it plays), it morphs to it.
    func updateFeaturedAspect(animated: Bool) {
        guard let featured, let pin = Self.featuredPin(of: featured), !pin.isText,
              let marker = canvas.featuredView(for: featured), marker.featuredHalo.isGrown
        else { return }
        let aspect = Self.mediaAspect(
            post: featuredPosts[pin.postID], videoSize: marker.card.videoRenderView.nativeVideoSize,
            imageSize: marker.card.imageView.image?.size
        )
        marker.featuredHalo.setGrownAspect(aspect, in: marker, animated: animated && view.window != nil)
        #if DEBUG
        if LaunchArgument.mapIconHudLog.isPassed() {
            let size = MapFeaturedHalo.grownSize(aspect: aspect, side: PinCardView.Face.media.side)
            print("MAPASPECT \(pin.postID.rawValue) aspect=\(aspect.map { String(format: "%.3f", $0) } ?? "nil") "
                  + "size=\(Int(size.width))x\(Int(size.height))")
        }
        #endif
    }

    /// A media post's shape, width ÷ height: the post's own (its first page
    /// for a carousel), else its clip's, else its picture's; nil when none is
    /// known — the grown marker stays square. The post's 1 is read as "not
    /// said" (the model's default), not as square. Pure.
    static func mediaAspect(post: GalleryPost?, videoSize: CGSize?, imageSize: CGSize?) -> CGFloat? {
        if let post, !post.pages.isEmpty, post.aspectRatio > 0, post.aspectRatio != 1 { return CGFloat(post.aspectRatio) }
        for size in [videoSize, imageSize] {
            if let size, size.width > 0, size.height > 0 { return size.width / size.height }
        }
        return nil
    }

    /// Whether a featured post's clip plays in its grown marker: a video,
    /// not a photo nor a carousel (which shows its picture). Pure.
    static func playsLive(_ post: GalleryPost) -> Bool {
        post.kind == .video && !post.isCollection
    }

    /// The featured post's grown marker, when `annotation` is featured and
    /// is a media post: the hero leaves from it and lands on it.
    func featuredMediaCard(for annotation: any MapMarker) -> PinCardView? {
        guard Self.same(annotation, featured) else { return nil }
        return canvas.featuredView(for: annotation)?.featuredMediaCard
    }

    // MARK: - The clip

    /// The clip asks again when the feed had nothing yet, and says when its
    /// own size is known.
    func wireFeaturedPlayback() {
        featuredPlayback.onRetry = { [weak self] in self?.refreshFeaturedPlayback() }
        featuredPlayback.onVideoSize = { [weak self] in self?.updateFeaturedAspect(animated: true) }
    }

    /// The featured video's clip plays while the map rests or moves slowly,
    /// in sight and free; it holds its frame while the map moves fast
    /// (`MapLivePick.isSlow`, #2621), and stops otherwise.
    func refreshFeaturedPlayback() {
        guard !isRegionTransitioning || livePick.playsWhileMoving else { return featuredPlayback.pause() }
        guard let featured, let pin = Self.featuredPin(of: featured),
              let marker = canvas.featuredView(for: featured),
              let card = marker.featuredMediaCard, featuredPosts[pin.postID].map(Self.playsLive) == true,
              view.window != nil, activeTransition == nil, offerSheet == nil, !isGuestLocked,
              UIApplication.shared.applicationState == .active
        else { return featuredPlayback.stop() }
        featuredPlayback.play(pin.postID, on: card)
    }

    // MARK: - The words

    private func featuredPost(_ id: PostID) -> GalleryPost? {
        if let post = featuredPosts[id] { return post }
        guard let held = heldTextPost(id) else { return nil }
        featuredPosts[id] = held
        return held
    }

    /// The featured post's nearest neighbours' words, asked for now, so a
    /// small pan lands on words in hand.
    func prefetchFeaturedPosts(
        around centre: CGPoint, among candidates: [(annotation: any MapMarker, pin: MapPin, point: CGPoint)]
    ) {
        let missing = candidates
            .sorted { hypot($0.point.x - centre.x, $0.point.y - centre.y) < hypot($1.point.x - centre.x, $1.point.y - centre.y) }
            .prefix(Self.featuredLookahead)
            .map(\.pin.postID)
            .filter { featuredPost($0) == nil }
        loadFeaturedPosts(missing)
    }

    private func loadFeaturedPosts(_ ids: [PostID]) {
        let wanted = ids.filter { featuredPosts[$0] == nil }
        guard !wanted.isEmpty else { return }
        let load = loadTextPosts
        Task { [weak self] in
            let posts = await load(wanted)
            guard let self else { return }
            featuredPosts.merge(posts) { _, new in new }
            // The featured post's words arrived: its bubble opens.
            guard let featured, let pin = Self.featuredPin(of: featured), posts[pin.postID] != nil
            else { return }
            showBubble(on: featured, animated: view.window != nil)
        }
    }

    // MARK: - The map's moments

    /// The map starts to move: a pick still waiting is dropped. The clip
    /// plays on until the map's motion says it is fast (#2621; it held its
    /// frame at once before, #2599).
    func featuredRegionWillChange() {
        featuredSettle.cancel()
        livePick.begin()
    }

    /// The map rests: the pick runs again a moment later — unless the map
    /// moves again first — and the clip plays on with it.
    func featuredRegionSettled() {
        scheduleFeaturedUpdate()
    }

    /// A marker kept through a re-cluster, its face changed (a group led by
    /// another post now, or a single moved on): if it is the featured one
    /// and its bubble speaks for a post it no longer shows, the bubble folds
    /// now — never the old words round a new face (the owner, 2026-11-09, a
    /// fast zoom) — and the next pick, once the map rests, opens the right one.
    func featuredMarkerChanged(_ annotation: any MapMarker) {
        guard Self.same(annotation, featured) else { return }
        let shown = canvas.featuredView(for: annotation)?.bubblePostID
        guard shown != Self.featuredPin(of: annotation)?.postID else { return }
        feature(nil, animated: true)
        if !isRegionTransitioning { scheduleFeaturedUpdate() }
    }

    /// Markers leave the map: the featured one among them folds — its clip
    /// stops — and the next pick features another. A query landing just
    /// after the pick takes markers away from a resting map, and its
    /// departed marker kept the slot, its clip playing off the map.
    func featuredDeparted(_ departing: [any MapMarker]) {
        guard let featured, departing.contains(where: { Self.same($0, featured) }) else { return }
        feature(nil, animated: true)
        if !isRegionTransitioning { scheduleFeaturedUpdate() }
    }

    /// The pick, `MapCentrePick.settleDelay` from now, once.
    private func scheduleFeaturedUpdate() {
        featuredSettle.schedule { [weak self] in
            guard let self, !isRegionTransitioning else { return }
            updateFeatured(animated: true)
        }
    }

    /// Markers arrived: the featured one stands out again (a view realized
    /// afresh) and opens its bubble, and one may be the first post.
    func featuredViewsAdded(_ markers: [any MapMarker]) {
        if let featured {
            for marker in markers where Self.same(marker, featured) {
                canvas.featuredView(for: marker)?.setFeatured(true, animated: false)
                // In sight, it opens as anywhere else (the halo asks the window).
                showBubble(on: featured, animated: true)
            }
        }
        // The first markers make the first pick — once the map rests.
        if featured == nil, !isRegionTransitioning { scheduleFeaturedUpdate() }
    }

    #if DEBUG
    /// The featured post, for the specs and the HUD.
    var debugFeaturedPostID: PostID? { featured.flatMap(Self.featuredPin(of:))?.postID }
    #endif
}
