import CoreModels
import Foundation
import UIKit

/// What the map does when the row's selection changes (#2703 §2, §3): the
/// filter the query carries and where the camera goes. Out of the map's
/// controller so the rule — the no-post refusal above all — is pinned
/// without an engine (`MapSelectionFollowerTests`).
///
/// - **Nothing** (everyone): the filter goes, the camera stays where it is.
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

    /// The toast's words.
    static let noPostsMessage = "No posts on the map yet"
    /// The flight: one ease, which a gesture interrupts.
    static let flight = MapCameraMotion.ease(duration: 0.8, curve: .easeInOut)

    private let authorPosts: any MapAuthorPostLocating
    private let viewport: () -> Viewport
    private let applyFilter: (MapFilter?) -> Void
    private let move: (MapRect, MapCameraMotion) -> Void
    private let flyToPlace: (String) -> Void
    private let revert: (MapRowSelection?) -> Void
    private let toast: (String) -> Void
    private let now: () -> Date

    /// The selection the map follows now: what a refused person reverts to.
    private(set) var applied: MapRowSelection?
    private var pending: Task<Void, Never>?

    init(
        authorPosts: any MapAuthorPostLocating,
        viewport: @escaping () -> Viewport,
        applyFilter: @escaping (MapFilter?) -> Void,
        move: @escaping (MapRect, MapCameraMotion) -> Void,
        flyToPlace: @escaping (String) -> Void,
        revert: @escaping (MapRowSelection?) -> Void,
        toast: @escaping (String) -> Void,
        now: @escaping () -> Date = Date.init
    ) {
        self.authorPosts = authorPosts
        self.viewport = viewport
        self.applyFilter = applyFilter
        self.move = move
        self.flyToPlace = flyToPlace
        self.revert = revert
        self.toast = toast
        self.now = now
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
            applyFilter(nil)
            return nil
        case .place(let url):
            applied = selection
            applyFilter(nil)
            flyToPlace(url)
            return nil
        case .person(let id):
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
        let shown = viewport()
        let band = MapAuthorFlight.band(of: shown.visible, size: shown.size, insets: shown.insets)
        let decision = MapAuthorFlight.decide(
            posts: posts, visible: band, size: shown.size, insets: shown.insets, now: now()
        )
        switch decision {
        case .noPosts:
            toast(Self.noPostsMessage)
            revert(applied)
        case .stay:
            applied = selection
            applyFilter(selection.filter)
        case .fly(let rect):
            applied = selection
            applyFilter(selection.filter)
            move(rect, Self.flight)
        }
    }
}
