import CoreLocation
import CoreModels
import DesignSystem
import MapsInterface
import UIKit

// "View" on a post its author has just published (#3108): the map travels to
// it, as the tap on Home does to the viewer (#3278), and its face is the one
// being looked at — on the reticle, heard, in its preview. A tap on the face
// then opens it, as any other.
extension MapsViewController: MapPostShowing {
    func showPost(_ post: PostID, at point: PostPlacePoint, unshown: @escaping @MainActor () -> Void) {
        mvp.postShowing.end()
        guard !isGuestLocked, let map = canvas as? any MapMarkerHearing else { return unshown() }
        // One move of the map: the opening's, still on its way, gives way.
        mvp.ownAreaWait?.cancel()
        if offerSheet != nil { closeOffer(returning: false) }
        // Someone else's posts are shown, or about to be: everyone's again,
        // the camera left where it is rather than flown back.
        let isAmongTheirs = viewModel.activeFilter != nil && displayed[Self.singleIdentity(post)] != nil
        if filterBar.selection != nil, !isAmongTheirs {
            selectionFollower.viewerMovedMap()
            selectInRow(nil)
        }
        let frame = PostPlaceScene.frame(around: point, size: view.bounds.size, insets: chromeInsets)
        if PostPlaceScene.flies(to: frame, from: canvas.visibleRect, isInView: faceInView(of: post, on: map) != nil) {
            canvas.setVisibleRect(frame, motion: mvp.postShowing.reducesMotion() ? .instant : .travel)
            canvas.releaseHeldLayout()
        }
        let touches = map.fingerTouches, pause = mvp.postShowing.pause
        let allowed = mvp.postShowing.looks
        mvp.postShowing.task = Task { [weak self] in
            var looks = allowed, onItsWay = MapPostShowingState.travelLooks
            while looks > 0 {
                guard let self, !Task.isCancelled else { return }
                // A finger on the map meanwhile: the viewer went elsewhere.
                guard map.fingerTouches == touches else { return mvp.postShowing.task = nil }
                if !isRegionTransitioning, bringsUp(post, on: map) { return mvp.postShowing.task = nil }
                // The trip takes nothing from the time the face has.
                if canvas.isTravelling, onItsWay > 0 { onItsWay -= 1 } else { looks -= 1 }
                await pause()
            }
            guard let self, !Task.isCancelled else { return }
            mvp.postShowing.task = nil
            unshown()
        }
    }

    /// Whether `post`'s face is drawn and heard; else asks for it, again at
    /// each look until it is: a neighbour's face the map picked as it came to
    /// rest gives it back.
    private func bringsUp(_ post: PostID, on map: any MapMarkerHearing) -> Bool {
        guard let marker = displayed[Self.singleIdentity(post)] else { return false }
        let isDrawn = faceInView(of: post, on: map) != nil
        // Hidden by a neighbour in a layout the camera's move held.
        if !isDrawn { canvas.releaseHeldLayout() }
        guard !map.hears(marker) else { return isDrawn }
        map.hear(marker)
        return false
    }

    /// `post`'s marker, when its face is on the screen as the map draws it.
    private func faceInView(of post: PostID, on map: any MapMarkerHearing) -> (any MapMarker)? {
        guard let marker = displayed[Self.singleIdentity(post)], canvas.shows(marker),
              let frame = map.drawnMarkerFrame(for: marker), !frame.isEmpty else { return nil }
        return view.bounds.inset(by: chromeInsets).contains(CGPoint(x: frame.midX, y: frame.midY)) ? marker : nil
    }

    /// Back in front (#3108): the faces of the posts published meanwhile are
    /// drawn, their pictures watched from now. The map drew nothing while the
    /// app was away, and a marker's picture is waited for 12 s only.
    func showPublishedWhileAway() {
        for case let marker as MapAnnotation in displayed.values where marker.pin.isJustPublished {
            canvas.refreshMarker(marker)
        }
    }
}

/// The way to a post asked for by name, from the tap on "View" to its face
/// heard.
struct MapPostShowingState {
    var task: Task<Void, Never>?
    /// The tile and the face's picture, once the map is there: about 4 s, then
    /// the post opens without the map.
    var looks = 80
    /// The trip before that (#3278), counted apart, and no longer than the
    /// longest one: a travel that never says it ended gives up too.
    static let travelLooks = Int((MapCalmCamera.longestTravel / look).rounded(.up))
    static let look: TimeInterval = 0.05
    /// Between two looks. A test's own.
    var pause: @MainActor () async -> Void = { try? await Task.sleep(for: .seconds(look)) }
    var reducesMotion: @MainActor () -> Bool = { MotionPreference.reducesMotion }

    mutating func end() {
        task?.cancel()
        task = nil
    }
}
