import CoreModels
import CoreNavigation
import DesignSystem
import FeedInterface
import LaunchArguments
import LocalStore
import MapsInterface
import MediaCore
import MediaPlayback
import PlaceInterface
import PostGrid
import Transitions
import UIKit

// The canvas's delegate: the map's moments, markers shown, selection,
// touch-down warm and flights (#2388, out of the map's file; through the
// canvas since #2611).

// MARK: - MapCanvasDelegate

extension MapsViewController: MapCanvasDelegate {
    func canvasWillMove(_ canvas: any MapCanvas) {
        // A zoom/pan started: hold annotation mutations until it settles.
        isRegionTransitioning = true
        hideHeardPill()
        #if DEBUG
        OfferLog.note("region will change")
        #endif
    }

    func canvasDidRest(_ canvas: any MapCanvas) {
        // Settled. The zoom level changed, so re-lay-out the clusters now (with
        // the settled projection), fold in anything a mid-flight diff staged,
        // then request the next page.
        isRegionTransitioning = false
        #if DEBUG
        logSettledCamera()
        #endif
        // The ceiling's camera distance, re-read at rest (#1907).
        depthClamp.calibrate()
        reconcileMarkersForSettle()
        flushPendingDiffs()
        scheduleQuery()
        placeHeardPillSoon()
        heardMenuLiftRested()
        seamMapRested()
    }

    func canvasDidMove(_ canvas: any MapCanvas) {
        queryWhileMoving()
    }

    func canvas(_ canvas: any MapCanvas, didShow markers: [any MapMarker]) {
        #if DEBUG
        MapZoomTimeline.mark("markers shown", "n=\(markers.count)")
        #endif
        // Markers are drawn now → warm the visible posts so a tap opens
        // instantly.
        prewarmVisiblePosts()
        peopleMarkersShown()
        #if DEBUG
        debugOpenFirstPinIfRequested(among: markers)
        #endif
    }

    func canvas(_ canvas: any MapCanvas, didTap marker: any MapMarker, picture: UIImage?) {
        usageTapped(marker)
        openAnnotation(marker, thumbnail: picture)
    }

    func canvas(_ canvas: any MapCanvas, touchDownOn marker: any MapMarker) {
        guard let annotation = marker as? MapAnnotation else { return }
        beginPlaybackWarm(for: annotation)
    }

    func canvas(_ canvas: any MapCanvas, touchEndedOn marker: any MapMarker, cancelled: Bool) {
        guard let annotation = marker as? MapAnnotation else { return }
        touchEnded(on: annotation, cancelled: cancelled)
    }

    func canvas(_ canvas: any MapCanvas, dressFor marker: any MapMarker) -> MapMarkerDress {
        dress(for: marker)
    }

    /// Opens a tapped marker's post(s) with the hero transition — a single pin
    /// opens its post, a cluster opens all its members (their ids are already
    /// held locally, no extra round-trip). The re-entrancy guard makes this
    /// safe to call from both the faces' tap and a programmatic
    /// `selectMarker`: whichever lands first wins, the other is a
    /// no-op while the flight is alive.
    // MARK: - Touch-down warm (#646)

    /// A finger landed on a lone marker: start its post's page player
    /// now, at the clip time its sheet shows plus the decode, so the page that
    /// opens on touch-up joins a running player instead of starting one.
    ///
    /// ⚠️ INTENT, NOT PROXIMITY. No player is started for a marker nobody
    /// touches, and this one belongs to the post's page, not to the marker
    /// (`GeoDiscoveryRepository.previewVideoURL`'s rule stands).
    /// Whether a marker tap only closes the open offer and opens nothing
    /// (#686). Pure, for tests.
    static func markerTapClosesOffer(offerOpen: Bool) -> Bool { offerOpen }

    /// What a marker tap does while an offer is up (#760): another locked
    /// country's teaser moves the offer straight to that country; its own
    /// teaser leaves it be; any other marker closes it (#686).
    enum TapUnderOffer: Equatable { case switchTo(String), keep, close }

    static func tapUnderOffer(teaserCountry: String?, offeredCountry: String?) -> TapUnderOffer {
        guard let teaserCountry else { return .close }
        return teaserCountry == offeredCountry ? .keep : .switchTo(teaserCountry)
    }

    /// The locked country `annotation` is a teaser for, if it is one.
    private func lockedTeaserCountry(of annotation: any MapMarker) -> String? {
        guard let pin = (annotation as? MapAnnotation)?.pin,
              case .offer(let code) = Self.markerTap(for: dress(for: annotation), countryCode: countryCode(of: pin))
        else { return nil }
        return code
    }

    func beginPlaybackWarm(for annotation: MapAnnotation) {
        // ⚠️ NOT `pin.kind == .video`: production classifies every media pin
        // `.photo` (`GeoDiscoveryRepository.kind(for:)`), sheet-wearing ones
        // included. Whether there is a clip to warm is the POST's answer, and
        // the feed gives it (`FlightPlaybackWarm.warmableClip`).
        // No warm under an open offer: the tap will only close it (#686).
        guard offerSheet == nil, openGate.canOpen, touchDownWarm.postID != annotation.pin.postID else { return }
        // The heard face already plays its post (#2769): its open joins that
        // player, and no second one starts.
        guard !heardFace.isHeard(annotation.pin.postID) else { return }
        let time = warmMediaTime(for: annotation)
        let id = annotation.pin.postID
        guard touchDownWarm.begin(id, start: { warmPlayback(id, time) }) else {
            #if DEBUG
            if LaunchArgument.zoomLiveLog.isPassed() {
                print("[zoom-live] touch-down warm: nothing to warm for \(id.rawValue)")
            }
            #endif
            return
        }
        #if DEBUG
        if LaunchArgument.zoomLiveLog.isPassed() {
            print(String(format: "[zoom-live] %.3f touch-down warm %@ at %@", CACurrentMediaTime(),
                         id.rawValue, time.map { String(format: "%.2fs", $0) } ?? "start"))
        }
        #endif
    }

    /// The touch is over. A cancelled one (the map took it) lets go now; one
    /// that ended gives the tap its turn to open the post first.
    func touchEnded(on annotation: MapAnnotation, cancelled: Bool) {
        touchDownWarm.touchEnded(on: annotation.pin.postID, cancelled: cancelled)
    }

    /// The clip time a warm for this marker should play from: the frame its
    /// sheet shows, plus the player's start-up.
    private func warmMediaTime(for annotation: MapAnnotation) -> TimeInterval? {
        guard case .sheet(let sheet)? = canvas.markerCard(for: annotation)?.shownPreview?.art,
              let frame = canvas.markerCard(for: annotation)?.previewDisplayedFrame else { return nil }
        return MapPinZoomSource.flightMediaTime(sheet: sheet, displayedFrame: frame,
                                                lead: MapPinZoomSource.warmMediaLead)
    }

    func openAnnotation(_ annotation: any MapMarker, thumbnail: UIImage?) {
        // ⚠️ AN OPEN OFFER SWALLOWS THE TAP (#686), as a tap on the map does:
        // tapping away is "no thanks". Here, ahead of everything, so the
        // instant tap, the engine's selection, VoiceOver and the DEBUG hooks all
        // meet it. A sheet already on its way down still swallows it — a fast
        // second tap must not open a post during the descent.
        if Self.markerTapClosesOffer(offerOpen: offerSheet != nil) {
            switch Self.tapUnderOffer(
                teaserCountry: lockedTeaserCountry(of: annotation), offeredCountry: offerSheet?.country.code
            ) {
            case .switchTo(let code):
                if let country = CountryAtlas.shared.country(code: code) { offer(country) }
            case .keep:
                break
            case .close:
                closeOffer(returning: true)
            }
            return
        }
        guard openGate.canOpen else { return }
        // The face's post, then the posts it hides (#2794).
        let hidden = (canvas as? MapboxCanvas)?.markersHidden(by: annotation) ?? []
        // The reader's first posts around it (#2926).
        let postIDs = readerPostIDs(opening: Self.postIDs(of: annotation, hidden: hidden))
        guard !postIDs.isEmpty else { return }
        // A locked country's marker is a teaser, not a door: it offers the
        // country — what the old locked badge did — and opens nothing.
        if let pin = (annotation as? MapAnnotation)?.pin {
            switch Self.markerTap(for: dress(for: annotation), countryCode: countryCode(of: pin)) {
            case .offer(let code):
                if let country = CountryAtlas.shared.country(code: code) { offer(country) }
                return
            case .closed:
                return
            case .open:
                break
            }
        }
        // A channel's showcase opens the channel itself (#3053), not the
        // post about it.
        if openShowcaseChannel(of: annotation) { return }
        let face = Self.face(of: annotation)
        // A heard text post's tile (#2952) flies, its picture the card's.
        let tile = (canvas as? MapboxCanvas)?.textTilePicture(for: annotation)
        let presentation = MapMarkerPresentation(
            face: face, showsTile: tile != nil, reducesMotion: HeroMotionPolicy.prefersNativePush
        )
        #if DEBUG
        // Which face a tapped marker wears decides its TRANSITION
        // (`MapMarkerPresentation`: media flies, everything else slides in,
        // #2015). Without this line, "the present animation is wrong" and
        // "this marker is not the face you think" are indistinguishable from
        // outside.
        print("[maps] tap face=\(face) presentation=\(presentation) tile=\(tile != nil) "
              + "posts=\(postIDs.count) first=\(postIDs.first?.rawValue ?? "-")")
        #endif
        switch presentation {
        case .plainPush where navigationController != nil:
            // ⚠️ EVERY NON-MEDIA MARKER (#2015, the owner 2026-11-01): a text
            // post — a text marker, an avatar, an emote, a GIF — opens with
            // the platform's own slide, and closes with it (the plain push
            // pins its native close). It opened as a window growing out of
            // the disc since #125. Through the feed's shared plain-push seam
            // so this screen gets the same swipe-back it gets everywhere.
            //
            // The map's own chrome is left alone on purpose: the filter bars
            // live in this view and slide out WITH it, where the flight has to
            // hide them because the map stays visible under the card. The tab
            // bar is hidden and restored by the seam, through the ordinary
            // appearance callbacks — keyed on `activeTransition == nil`,
            // which is exactly what this path is. The marker stays on the map
            // under the push.
            guard openGate.openBegan(.plainPush) else { return }
            // No place page under the feed: the map's markers are posts, and
            // the hierarchy band's place route went with the clusters (#2689).
            // The face is exact about the post the feed opens on (see
            // `MapMarkerPresentation`): a pin's posts are ids, so a cold open
            // slides in before its model, on the floor this picks (#2723).
            pushPlainSnapFeed(postIDs, self, nil, MapMarkerPresentation.openingPage(face: face), readerOnward())
            attachReader(to: navigationController?.topViewController)
        case .plainPush, .hero:
            // No stack to push onto: the window has nowhere to open, so the
            // feed is presented instead — the same concession the plain push
            // already made.
            presentSnapFeed(postIDs: postIDs, from: .marker(annotation), thumbnail: tile ?? thumbnail)
        }
    }

    /// Everything the tapped marker stands for, in the order the feed should
    /// page through it: one post for a lone pin, the WHOLE group for a cluster
    /// with its representative first.
    ///
    /// The same answer whatever the posts are. A marker's posts are already
    /// held client-side, so a text post, a
    /// photo and a video that happen to sit on the same corner all travel
    /// together into one swipeable feed — the presentation differs (see
    /// `MapMarkerPresentation`), never the corpus.
    ///
    /// Pure and static so the passthrough can be tested without a live
    /// map: dropping members here would be invisible on screen — the
    /// feed would simply end early — which is exactly the kind of silent
    /// truncation a test has to pin.
    static func postIDs(of annotation: any MapMarker) -> [PostID] {
        switch annotation {
        case let pin as MapAnnotation: [pin.pin.postID]
        default: []
        }
    }

    /// ⚠️ A FACE STANDS FOR THE POSTS IT HIDES (#2794, the owner
    /// 2026-12-08). Since the clusters went (#2675, #2676) a tap opened one
    /// post, and a post the placement hid (`PlacementPass`) was on no face
    /// and in no feed: unreachable at that zoom. The tapped face's post
    /// first, then the ones it hides (`PlacementLayout.groups`), in the
    /// pass's priority order, no duplicates — a swipe away, whatever the
    /// presentation the face picks. Pure and static, as above.
    static func postIDs(of annotation: any MapMarker, hidden: [any MapMarker]) -> [PostID] {
        var ids = postIDs(of: annotation)
        guard !ids.isEmpty else { return [] }
        for marker in hidden {
            for id in postIDs(of: marker) where !ids.contains(id) { ids.append(id) }
        }
        return ids
    }

    /// The MARKER's window, asked for at close time.
    ///
    /// Identical to the arguments the text-pin route already passes, so the two
    /// routes' windows are the same window — a marker opened as a hero and a
    /// marker opened as a reveal close the same way. The extra `dismissalDidEnd`
    /// is the close-out the hero's own `onSourceReturned` performs and a card
    /// close never reaches; the concealment is paid back by the animator.
    func markerRevealOrigin(for annotation: any MapMarker) -> TextRevealOrigin {
        MapPinRevealSource.origin(
            canvas: canvas,
            annotation: annotation,
            face: Self.face(of: annotation),
            dress: dress(for: annotation),
            concealMarker: { [weak canvas] concealed in
                canvas?.setMarkerHidden(concealed, for: annotation)
            },
            depthView: { [weak self] in self?.view },
            dismissalDidEnd: { [weak self] committed in
                guard let self else { return }
                // ⚠️ REPORTED WHATEVER THE OUTCOME. This is the reveal route's
                // ONLY terminal signal, and the gate needs the cancelled case
                // as much as the committed one.
                openGate.dismissalBegan()
                openGate.dismissalEnded(committed: committed)
                guard committed else { return }
                // A BACKSTOP — the close's commit has normally shown the dock.
                // A card close finished the flight's pop: the session's
                // close-out, the gate already settled above.
                activeSession?.close(.abandoned)
            }
        )
    }

    /// The face the tapped marker is wearing, so the flight card takes off as
    /// its twin — a symbol pin must not fly as an empty square.
    /// Internal (not private) only for the +QA hooks.
    static func face(of annotation: any MapMarker) -> PinCardView.Face {
        (annotation as? MapAnnotation).map { PinCardView.Face.of($0.pin) } ?? .media
    }

    /// The hero session's ONE close-out per ending (`HeroPushSession.Ending`).
    private func heroSessionDidClose(_ ending: HeroPushSession.Ending, source: MapPinZoomSource) {
        activeSession = nil
        barsStack.alpha = 1
        switch ending {
        case .toIntermediate:
            // A screen that leased the stack's slot is the screen now — none
            // does on the map since its place page went (#2689); kept, as
            // the session can end so. The present flight hid the tapped
            // marker, and nothing on that path would ever restore it.
            openGate.dismissedToIntermediate()
            source.setZoomSourceHidden(false)
            return
        case .reversed:
            openGate.presentationCancelled()
            // The card close armed beside the flight serves a feed that
            // never showed; released a turn later, as the closing callbacks
            // of these objects may still be unwinding.
            let abandonedClose = cardClose
            cardClose = nil
            DispatchQueue.main.async { withExtendedLifetime(abandonedClose) {} }
        case .returned:
            openGate.dismissalBegan()
            openGate.dismissalEnded(committed: true)
        case .abandoned:
            break // whoever ended it settled the gate
        }
        tabBarController?.showTabBarNativelyNextTurn()
        // The flight froze the bars' inset (`syncBarsPosition` stands down
        // while one is up); the screen is at rest again.
        syncBarsPosition()
    }

    /// An interactive close the viewer abandoned: the feed is staying.
    private func heroDismissalCancelled() {
        // The feed is STAYING, so the gate does not reopen — it goes back to
        // `.open`, which is what `committed: false` means.
        openGate.dismissalBegan()
        openGate.dismissalEnded(committed: false)
        // The feed is staying up: the filter bars go back down behind it.
        // The dock was never raised — it waits for a COMMITTED release.
        barsStack.alpha = 0
    }

    #if DEBUG
    /// `-maps-demo-grab [delay]`: a scripted grab once the feed has landed.
    /// `[delay]`, for the reason its two siblings grew one: a run that PAGES
    /// the feed first cannot be scripted against a hard-coded 1.5s.
    private static func debugScheduleDemoGrab(on transition: ZoomTransitionController) {
        guard LaunchArgument.mapsDemoGrab.isPassed() else { return }
        let delay = LaunchArgument.mapsDemoGrab.doubleValue() ?? 1.5
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak transition] in
            transition?.debugScriptedGrab()
        }
    }
    #endif

    /// The flight's source: the tapped marker, or a row face (#2934, the
    /// stories) — one source and one card for every map hero. It flies its
    /// still; the touch-down warm only starts the page's video sooner (#2610).
    func makePinZoomSource(
        from anchor: MapHeroAnchor, thumbnail: UIImage?, leaving feedVC: UIViewController, liveView: UIView? = nil
    ) -> MapPinZoomSource {
        MapPinZoomSource(
            canvas: canvas,
            row: filterBar,
            anchor: anchor,
            thumbnail: thumbnail,
            liveView: liveView,
            // A heard text post's tile flies as a media's cover (#2952).
            face: anchor.marker.map { marker in
                (canvas as? MapboxCanvas)?.textTile(for: marker) != nil ? .media : Self.face(of: marker)
            } ?? .media,
            // The marker's ring and badge ride the flight, so the card is the
            // tapped marker's twin down to its furniture.
            dress: anchor.marker.map { dress(for: $0) } ?? .neutral,
            // Asked at DISMISSAL staging, so it reports where the viewer
            // actually stopped rather than where they started. Only the
            // card's departure face adapts to it.
            departureCover: { [weak self, weak feedVC] landing in
                self?.returnCover(to: landing, leaving: feedVC) ?? .none
            },
            awaitDepartureCover: { [weak self, weak feedVC] landing, report in
                self?.awaitReturnCover(to: landing, leaving: feedVC, then: report)
            },
            // The person in front's row face for the stories (#2934); a map
            // face's reader comes home to that face.
            landing: { [weak self] in self?.readerLanding() }
        )
    }

    /// Defensive: without the hero seam (or a stack), the feed shows plainly.
    private func presentFeedPlainly(_ feedVC: UIViewController) {
        if let nav = navigationController {
            feedVC.hidesBottomBarWhenPushed = true
            nav.pushViewController(feedVC, animated: true)
        } else {
            present(feedVC, animated: true)
        }
    }

    /// The map's hero into the reader (`HeroPushSession`): from a tapped
    /// face, or from a row face for the stories (#2934) with `pagePicture`,
    /// the opened post's cover the card dissolves into.
    func presentSnapFeed(postIDs: [PostID], from anchor: MapHeroAnchor, thumbnail: UIImage?, pagePicture: URL? = nil) {
        // The page about to open joins the player its touch-down started
        // (#646); any other post's warm has nothing to hand over. The marker
        // flies its still: its warm starts the page sooner.
        // The heard face's post (#2769): the page joins ITS player — picture
        // and sound carry on, no restart — and the card flies its live
        // picture. Any touch-down warm then ends unopened.
        let liveView = heardFace.isHeard(postIDs.first) ? heardFace.current?.playback.makeLiveView() : nil
        // Its player is kept for the face: the reader closes home to it,
        // live (#2926).
        let heard = heardFace.takeForOpen(postIDs.first)
        let warm = touchDownWarm.takeForOpen(heard == nil ? postIDs.first : nil)
        #if DEBUG
        if LaunchArgument.zoomLiveLog.isPassed() {
            print(String(format: "[zoom-live] %.3f open: warm=%@ heard=%@", CACurrentMediaTime(),
                         warm == nil ? "none" : "joins", heard == nil ? "no" : "joins"))
        }
        #endif
        let feedVC = makeSnapFeed(postIDs, readerOnward())
        attachReader(to: feedVC)
        guard let nav = navigationController,
              let destination = feedVC as? any ZoomTransitionDestination else {
            // ⚠️ THE DEFENSIVE BRANCH TAKES THE LOCK TOO. It set neither flag,
            // so two taps could `present` twice — and presenting over a
            // presentation raises rather than degrades.
            guard openGate.openBegan(.modalFallback) else { return }
            presentFeedPlainly(feedVC)
            return
        }
        let source = makePinZoomSource(from: anchor, thumbnail: thumbnail, leaving: feedVC, liveView: liveView)
        // A row face is not the post: the card dissolves into the page's
        // picture, from memory or as soon as it loads.
        if let url = pagePicture,
           let image = flightPicture(url, late: { [weak source] image in source?.pagePictureArrived(image) }) {
            source.pagePictureArrived(image)
        }
        let openedPost = postIDs.first
        // The face SHOWS its clip under the held card, not merely draws (#3003).
        source.liveFaceDraws = { [weak self] in
            guard let self, heardFace.drawsLive(openedPost) else { return self == nil }
            return (canvas as? MapboxCanvas)?.faces.heardShowsLiveUnderCard() ?? true
        }
        if heard != nil { source.faceArrival = faceArrival(opened: openedPost, leaving: feedVC) }
        // A *push*, not a modal: the feed joins this tab's stack, so the one
        // navigation bar cross-fades the map's items into the feed's back item
        // + author capsule natively — no second bar to pop in over the first.
        // The transition object is the stack's delegate for the feed's
        // lifetime.
        guard openGate.openBegan(.hero) else { return }
        let session = HeroPushSession(source: source, destination: destination, on: nav)
        let transition = session.controller
        activeSession = session

        // ONE close-out per ending (`HeroPushSession.Ending`). The session has
        // already ended its leases on the stack's delegate slot.
        //
        // ⚠️ `.reversed` is the flight caught mid-air and thrown back, which
        // once had no handler here at all: the latch stayed set and every
        // marker tap for the rest of the session did nothing.
        session.onClose = { [weak self, source] ending in
            self?.heroSessionDidClose(ending, source: source)
        }

        var didLand = false
        transition.onDestinationShown = { [weak self, weak transition] in
            // Landed (fires again if a detail above the feed pops back — the
            // flight-scoped work must run once): release the donor player.
            guard !didLand else { return }
            didLand = true
            self?.openGate.destinationShown()
            #if DEBUG
            if let transition { Self.debugScheduleDemoGrab(on: transition) }
            #endif
        }
        // ⚠️ THE BAR IS NOT THE FLIGHT'S, and nothing here writes its alpha.
        // UIKit shows it once the close is committed (`viewWillAppear`'s
        // policy, and the feed's own close); this is the backstop. See
        // `TabBarRevealPolicy`.
        transition.onDismissalCancelled = { [weak self] in
            self?.heroDismissalCancelled()
        }
        // Accessing `view` loads it so the grab-to-dismiss pan can attach.
        // Both axes fly home to the marker.
        transition.attachInteractiveDismissal(to: feedVC.view) { [weak feedVC] in
            // ⚠️ NOTHING ABOUT THE DOCK AT GRAB-BEGIN any more. It used to
            // put the bar's state back here at alpha 0 and show it at the
            // landing. A grab is a question until it is released: the pop
            // below runs this screen's `viewWillAppear`, which restores the
            // filter bars and hands the dock to `TabBarRevealPolicy` —
            // UIKit shows it when the release commits.
            feedVC?.closeScreen(whenBusy: .drop)
        }
        // Tab bar managed by hand, NOT hidesBottomBarWhenPushed: that flag's
        // bottom-bar choreography doesn't scrub with a custom interactive pop
        // (the bar snaps in at pop-begin and flashes over the feed when a grab
        // cancels). By hand — through UIKit's API, on UIKit's animation — it
        // leaves with the lift-off, stays hidden through cancelled grabs,
        // and comes back once a close is committed. Constraint: a
        // programmatic cross-tab route while the feed is pushed would find the
        // bar hidden — today no such route fires from inside the feed.
        tabBarController?.hideTabBarNatively()
        setFilterBar(hidden: true)
        session.takeDelegateSlot()
        // ⚠️ NOT pre-paying the destination's layout here, and the empty space
        // is deliberate.
        //
        // For You calls `zoomPrepareForPresentation` before its own push, and
        // the same call was added here for parity. It is the wrong trade on
        // this screen: the map builds a FRESH feed on every tap
        // (`makeSnapFeed`), so the layout it pre-pays is a cold one, and it
        // runs synchronously — plus a `CATransaction.flush` — between the
        // finger coming up and the flight starting. Reported as a long pause
        // between tapping a marker and the animation beginning, which is worse
        // than the frame pacing it was buying: a stall the viewer is waiting
        // through beats one they are watching an animation through.
        //
        // The seam is left in place (`ZoomTransitionDestination`), because the
        // measurement that would justify calling it — a cold feed laid out off
        // the tap's critical path — is the thing to take before trying again.
        // An ordinary push.
        nav.pushViewController(feedVC, animated: true)
        // ⚠️ UNCONDITIONALLY. A marker had no slide driver at all, so its
        // chevron fell through to UIKit's native pop — the hero declines a
        // `.card` close outright, and nothing else was listening.
        // `arbitratesWithHeroGrab` keeps the two grabs disjoint and the
        // `.hero` forward happens before any geometry is read, so a media
        // post's close is still the flight. A row face's reader holds one
        // kind of page (#1421): media only, nothing for a card to carry.
        // A heard text post's tile (#2952) takes every close through the hero,
        // its text pages included (`zoomLandingTakesTextPage`): no card close
        // beside it — ONE close, the way it opened.
        guard let annotation = anchor.marker, !source.zoomLandingTakesTextPage else { return }
        attachCardCloseAlongsideFlight(feed: feedVC, markerOrigin: markerRevealOrigin(for: annotation), on: nav)
    }

    /// A dismissal for the posts this flight cannot carry.
    ///
    /// ⚠️ THE FEED IS A PAGER AND THE PRESENTATION WAS CHOSEN AT THE TAP. A
    /// media-faced marker opens with a hero; swipe to a TEXT post and there is
    /// no media left for that hero to fly. Both zoom grabs then refuse —
    /// `ZoomDismissInteractionController` gates on `zoomDismissalKind != .card`
    /// BEFORE it looks at the axis, so the horizontal one refuses too — and
    /// the native edge pop is already disclaimed. Measured: on that page the
    /// drag did nothing at all, on either axis, and the back chevron was the
    /// only way out.
    ///
    /// For You hit this first and answered it with exactly this driver
    /// (`attachCardCloseAlongsideFlight`). `arbitratesWithHeroGrab` is what
    /// divides the work: each side refuses the other's kind, so exactly one
    /// claims any grab. Every close lands on the MARKER: the place page that
    /// a downward close once landed on went with the clusters (#2689).
    private func attachCardCloseAlongsideFlight(
        feed: UIViewController, markerOrigin: TextRevealOrigin, on nav: UINavigationController
    ) {
        let slide = InteractiveSlideDismissal()
        cardClose = slide
        // It holds the stack's slot on the flight's behalf.
        activeSession?.registerForwarder(slide)
        #if DEBUG
        print("[card-close] map armed")
        #endif
        // ⚠️ FIRST, because arming resets the driver — every setter below
        // (`fallbackSlideAxis` among them) has to land after it.
        armCardClose(slide, feed: feed, markerOrigin: markerOrigin)
        // ⚠️ THE DEFAULT AXES, deliberately restored. Restricting the window
        // to `[.vertical]` made a horizontal grab a percent-driven SLIDE, and
        // the chevron a plain one — which is the fallback that was filmed. Both
        // now close as a window onto the marker; `fallbackSlideAxis` stays as
        // the floor for the case where no geometry could be staged at all.
        slide.fallbackSlideAxis = .horizontal
        // The bottom chrome is NOT the closing window's: the filter bars come
        // back from `viewWillAppear` and the dock through UIKit once the close
        // is committed (the feed's own close, and `viewWillAppear`'s policy),
        // with the marker origin's `dismissalDidEnd` as the landing's
        // backstop — exactly as the hero's own return does.
        slide.onFeedPopped = { [weak self] _ in
            self?.cardClose = nil
        }
        // AFTER the push, so the flight controller is what `install` captures
        // and a `.hero` pop forwards straight back to it.
        slide.install(on: nav)
        #if DEBUG
        debugScriptCardCloseIfRequested(slide)
        #endif
    }

    /// The map's landing, armed through the SHARED helper
    /// (`armAsCardCloseAlongsideFlight`) — the close For You, a profile and
    /// the place page's own tiles make.
    ///
    /// What the helper brings is the shared rules: both axes, arbitrated
    /// against the hero grab, the reset, and a staging asked ONLY for a close
    /// that carries a card. What stays here is only the landing: the marker's
    /// window.
    ///
    /// ⚠️ RESTAGED ON EVERY ATTEMPT (`restagesOnEveryAttempt`), not once: the
    /// marker is rebuilt at every ask — a pure build whose rect and stand-in
    /// are resolved at ask time (`MapPinRevealSource.origin`), so a recycled
    /// or moved marker view is found again on the next attempt.
    private func armCardClose(
        _ slide: InteractiveSlideDismissal, feed: UIViewController, markerOrigin: TextRevealOrigin
    ) {
        // ⚠️ `slide` WEAKLY: the driver owns this closure and the closure
        // writes back through the driver, so a strong capture is a retain
        // cycle — every card close ever staged would keep its driver alive
        // for the life of the process, one per opened post, and invisible to
        // every census, because what leaks is a DRIVER and nothing counts
        // those. `cardClose = nil` cannot help: the cycle holds the object
        // whether or not this controller still points at it.
        slide.armAsCardCloseAlongsideFlight(
            on: feed, restagesOnEveryAttempt: true
        ) { [weak self, weak slide] feed, axis in
            guard let self, let slide else { return false }
            slide.revealGeometry = self.makeRevealGeometry(feed, markerOrigin, nil)
            #if DEBUG
            if LaunchArgument.grabLog.isPassed() {
                print("[card-close] stage axis=\(axis)"
                      + " geometry=\(slide.revealGeometry != nil)")
            }
            #endif
            return slide.revealGeometry != nil
        }
    }
}
