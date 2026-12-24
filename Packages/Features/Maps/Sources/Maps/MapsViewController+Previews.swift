import CoreLocation
import CoreModels
import CoreNavigation
import DesignSystem
import FeedInterface
import LaunchArguments
import LocalStore
import MapsInterface
import MediaCore
import MediaPlayback
import PostGrid
import UIKit

// Predictive prefetch and the map's interaction (#2388, out of the map's file)
extension MapsViewController {
    // MARK: - Predictive prefetch

    /// Warms the full post behind every visible marker, so a tap opens the
    /// snap feed from cache with no metadata desync. Capped;
    /// cancels the prior sweep so a fast pan never piles up speculative fetches.
    /// The ONLY place in this feature that writes the map's interaction.
    ///
    /// ⚠️ ONE WRITE, NOT FOUR FLAGS. `isUserInteractionEnabled` covers both
    /// halves at once — the map's own pan/pinch/rotate AND the faces' tap
    /// recognizer, both on the canvas's view. Hit-testing never descends into a
    /// view that is not interactive, so one write starves both, which is
    /// exactly the "a second post opened over the first" case. A programmatic
    /// `selectMarker` is unaffected, so the DEBUG openers and any deep link
    /// still work.
    ///
    /// The map's own bar items go with it: they sit ABOVE the transition
    /// container, so neither the hero's shield nor the reveal's host covers
    /// them, and the bell pushes onto the very stack the flight is animating.
    /// All but the "+" (`staysEnabled`).
    func applyMapInteraction() {
        let inert = openGate.mapIsInert
        // The guest lock rides the SAME write (#564): two writers of one
        // property would undo each other.
        mapView.isUserInteractionEnabled = Self.mapIsInteractive(inert: inert, guestLocked: isGuestLocked)
        navigationItem.leftBarButtonItems?.forEach { $0.isEnabled = !inert }
        navigationItem.rightBarButtonItems?.forEach { $0.isEnabled = !inert || Self.staysEnabled($0) }
    }

    /// The "+" (a guest's Sign in) keeps its colour while a post opens or
    /// closes (#3139): a prominent item switched off turns grey, and it came
    /// back grey for about a second at every close, then jumped to pink. It
    /// needs no lock: what it opens is presented over the tab bar, never
    /// pushed onto the stack the flight animates.
    static func staysEnabled(_ item: UIBarButtonItem) -> Bool {
        item.identifier == CreateBarItem.identifier
    }

    /// Warms the visible posts' data, the top three's first: the heard face
    /// (#2769) is chosen among posts the feed knows, so once they are warm
    /// it is chosen again — a three picked before its posts arrived would
    /// otherwise stay silent until it changed. The text posts among them
    /// warm their page's opening too (#2855, `textOpenings`).
    func prewarmVisiblePosts() {
        let visible = canvas.markers(in: canvas.visibleRect)
        var ids: [PostID] = []
        var seen = Set<PostID>()
        func add(_ id: PostID) { if seen.insert(id).inserted { ids.append(id) } }
        for top in (canvas as? MapboxCanvas)?.topThreeTops ?? [] { add(top.postID) }
        for element in visible {
            // A locked marker never opens, so there is nothing to warm.
            if let pin = element as? MapAnnotation, isInUnlockedCountry(pin.pin) {
                add(pin.pin.postID)
            }
        }
        guard !ids.isEmpty else { return }

        let batch = Array(ids.prefix(Self.prewarmCap))
        prewarmTextOpenings(Self.textOpenings(among: batch, pins: pins, opens: isInUnlockedCountry))
        prewarmTask?.cancel()
        let prewarm = self.prewarm
        prewarmTask = Task { [weak self] in
            await prewarm(batch)
            guard !Task.isCancelled else { return }
            self?.refreshHeardFace()
        }
    }

    /// The posts whose text page's OPENING is warmed (#2855, the owner
    /// 2026-12-11): the text markers among the top three and the visible
    /// markers, in the sweep's order — the top three first. A media marker
    /// keeps the first comments every marker warms: it opens on its media,
    /// not on a screenful of comments. A post in a locked country never
    /// opens (`opens`), so it warms nothing. Pure, for tests.
    ///
    /// ⚠️ TEXT ONLY, AND WITHIN THE SWEEP'S CAP: a screenful asks the replies
    /// of every thread it shows, one request each.
    static func textOpenings(among ids: [PostID], pins: [PostID: MapPin], opens: (MapPin) -> Bool) -> [PostID] {
        ids.filter { id in pins[id].map { $0.isText && opens($0) } ?? false }
    }
}
