import CoreModels
import Foundation
import MapsInterface
import UIKit

/// What the map does when the row's selection changes (#2703 §2, §3): the
/// filter the query carries and where the camera goes. Out of the map's
/// controller so the rule — the no-post refusal above all — is pinned
/// without an engine (`MapSelectionFollowerTests`).
///
/// - **Nothing** (everyone): the filter goes, and the camera flies back to
///   where it was before the selection — unless the viewer moved the map
///   themselves meanwhile (#2712 §4, `MapSelectionCamera`).
/// - **A place**: everyone's posts (no place filter on the wire), and one
///   flight there (`flyToPlace`).
/// - **A person**: their posts are asked for across the whole map
///   (`MapAuthorPostLocating`). None: the toast, the row goes back to what
///   was selected before, and nothing else changes. Otherwise their filter
///   applies, and the camera stays (3 or more already in view) or flies to
///   their most active group (`MapAuthorFlight`).
@MainActor
final class MapSelectionFollower {
    /// What the map shows, asked when a decision is made.
    struct Viewport {
        /// The whole view's visible rect, in map points.
        var visible: MapRect
        var size: CGSize
        /// The chrome's room: the top bar, the row, the tab bar.
        var insets: UIEdgeInsets
    }

    /// What the follower does to the map and the row, the map's controller's.
    struct Actions {
        /// What the map shows, asked when a decision is made.
        var viewport: () -> Viewport
        /// The camera now: kept at a selection, to return to (#2712).
        var camera: () -> MapCamera
        /// The filter, with the person's posts when known: the map shows
        /// only those at once, before any answer or flight (#2712).
        var applyFilter: (MapFilter?, [MapAuthorPost]) -> Void
        var move: (MapRect, MapCameraMotion) -> Void
        /// Back to a kept camera, on deselection (#2712).
        var restore: (MapCamera, MapCameraMotion) -> Void
        var flyToPlace: (String) -> Void
        var revert: (MapRowSelection?) -> Void
        var toast: (String) -> Void
        /// A person's posts landed (#2813): the folded row's chips.
        var landed: (MapRowSelection, [MapAuthorPost]) -> Void = { _, _ in }
    }

    /// The toast's words: the search's too (#2713).
    static let noPostsMessage = MapPresenceMessage.noPosts
    /// The flight: one ease, which a gesture interrupts.
    static let flight = MapCameraMotion.ease(duration: 0.8, curve: .easeInOut)

    private let authorPosts: any MapAuthorPostLocating
    private let actions: Actions
    private let now: () -> Date
    /// The camera from before the selection (#2712 §4).
    private(set) var camera = MapSelectionCamera()

    /// The selection the map follows now: what a refused person reverts to.
    private(set) var applied: MapRowSelection?
    private var pending: Task<Void, Never>?

    init(authorPosts: any MapAuthorPostLocating, actions: Actions, now: @escaping () -> Date = Date.init) {
        self.authorPosts = authorPosts
        self.actions = actions
        self.now = now
    }

    /// The viewer moved the map themselves — a pan, a pinch, a tilt, a
    /// rotation or the edge zoom, never a flight: deselecting then leaves
    /// the camera where they took it (the owner's choice, #2712).
    func viewerMovedMap() {
        camera.viewerMoved()
    }

    /// Follows `selection`. A person's answer arrives later; a newer
    /// selection supersedes it. Returns the task, for tests to await.
    @discardableResult
    func follow(_ selection: MapRowSelection?) -> Task<Void, Never>? {
        pending?.cancel()
        pending = nil
        switch selection {
        case nil:
            applied = nil
            actions.applyFilter(nil, [])
            if let kept = camera.deselecting() { actions.restore(kept, Self.flight) }
            return nil
        case .place(let url):
            camera.selecting(from: actions.camera)
            applied = selection
            actions.applyFilter(nil, [])
            actions.flyToPlace(url)
            return nil
        case .person(let id):
            // Kept at the tap, before the answer and any flight.
            camera.selecting(from: actions.camera)
            let task = Task { [weak self, authorPosts] in
                let posts = await authorPosts.posts(by: id)
                guard let self, !Task.isCancelled else { return }
                self.land(.person(id), posts: posts)
            }
            pending = task
            return task
        }
    }

    private func land(_ selection: MapRowSelection, posts: [MapAuthorPost]) {
        let shown = actions.viewport()
        let band = MapAuthorFlight.band(of: shown.visible, size: shown.size, insets: shown.insets)
        let decision = MapAuthorFlight.decide(
            posts: posts, visible: band, size: shown.size, insets: shown.insets, now: now(), view: shown.visible
        )
        switch decision {
        case .noPosts:
            actions.toast(Self.noPostsMessage)
            actions.revert(applied)
            // Refused with nothing selected before: no selection is held,
            // and the camera never moved.
            if applied == nil { camera.forget() }
        case .stay:
            applied = selection
            actions.applyFilter(selection.filter, posts)
            actions.landed(selection, posts)
        case .fly(let rect):
            applied = selection
            // The filter first: the map shows only their posts before the
            // camera leaves (the owner, 2026-12-04: "faire le tri des que
            // l'utilisateur selectionne l'avatar").
            actions.applyFilter(selection.filter, posts)
            actions.move(rect, Self.flight)
            actions.landed(selection, posts)
        }
    }

    /// A chip of the folded row (#2813): the camera flies to its posts —
    /// "All" fits them all, a place fits its own. A flight the viewer did
    /// not make: closing still returns to the camera from before.
    func fly(to posts: [MapAuthorPost]) {
        guard !posts.isEmpty else { return }
        let shown = actions.viewport()
        let rect = MapAuthorFlight.frame(posts.map(\.coordinate), size: shown.size, insets: shown.insets)
        actions.move(rect, Self.flight)
    }
}
