import CoreModels
import LaunchArguments
import UIKit

/// The featured post while the map moves (#2621): the canvas's motion each
/// frame (`MapMotionMeter`) goes to the live pick (`MapLivePickDriver`), which
/// reads the same candidates as the rest pick — the markers the map keeps, in
/// the open part, never a departing one nor a locked country's media — and
/// features, keeps or folds through the same `feature(_:animated:)`.
extension MapsViewController: MapLivePickHost {
    /// In sight, signed in, and no post opening, open or closing: a hero
    /// leaving from the featured marker mid-move keeps it.
    var livePickMayRun: Bool {
        view.window != nil && !isGuestLocked && activeTransition == nil && openGate.canOpen
    }

    var liveFeaturedID: PostID? { featured.flatMap(Self.featuredPin(of:))?.postID }

    /// The featured marker's point in the open part — the candidates' own
    /// test, so a marker under the bars or off screen is gone.
    var liveFeaturedIsVisible: Bool {
        guard let featured, canvas.holds(featured), let point = canvas.pickPoint(for: featured) else { return false }
        return featuredOpenRect.contains(point)
    }

    func liveCandidates() -> [MapLivePick<PostID>.Candidate] {
        let open = featuredOpenRect
        let centre = CGPoint(x: open.midX, y: open.midY)
        return featuredCandidates().map { candidate in
            MapLivePick.Candidate(
                id: candidate.pin.postID, distance: hypot(candidate.point.x - centre.x, candidate.point.y - centre.y)
            )
        }
    }

    func featureLive(_ id: PostID?) {
        guard let id else { return feature(nil, animated: true) }
        let candidates = featuredCandidates()
        guard let picked = candidates.first(where: { $0.pin.postID == id }) else { return }
        #if DEBUG
        if LaunchArgument.mapIconHudLog.isPassed() {
            print(String(format: "MAPLIVE pick %@ speed=%.0f", id.rawValue, livePickSpeedForLog))
        }
        #endif
        feature(picked.annotation, animated: true)
        let open = featuredOpenRect
        prefetchFeaturedPosts(around: CGPoint(x: open.midX, y: open.midY), among: candidates)
    }

    /// Slow: the clip plays on; fast: it holds its frame.
    func liveSpeedChanged() {
        #if DEBUG
        if LaunchArgument.mapIconHudLog.isPassed() {
            print(String(format: "MAPLIVE slow=%d speed=%.0f", livePick.playsWhileMoving ? 1 : 0, livePickSpeedForLog))
        }
        #endif
        refreshFeaturedPlayback()
    }

    #if DEBUG
    private var livePickSpeedForLog: Double { Double(livePick.lastMotion?.speed ?? -1) }
    #endif
}
