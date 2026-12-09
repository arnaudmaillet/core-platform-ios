import CoreLocation
import UIKit

/// Where the camera goes when a person is selected in the row (#2703 §3).
/// Pure, so the rule is pinned without an engine (`MapAuthorFlightTests`):
///
/// - **no post** on the map: nothing to show — the toast, and no selection;
/// - **at least 3** of their posts already in view: the camera stays;
/// - else **a zoom out from where the map is** (#2813, the owner
///   2026-12-10: "dézoomer de l'endroit actuel jusqu'à ce qu'il y ait
///   quelques résultats"): the centre kept, just far enough out to take in
///   3 of their posts (all of them with fewer), at most `maxZoomOut`;
/// - only when that is not enough, **one flight to their most active
///   group**: their geotagged
///   posts grouped by proximity (about 50 km), the group with the most posts
///   in the last 30 days (else the largest) framed in the band the chrome
///   leaves — never all of them: one post in Tokyo and ten in Paris would
///   frame a world showing nothing.
enum MapAuthorFlight: Equatable {
    case noPosts
    case stay
    case fly(MapRect)

    /// How far two posts may stand to belong to one group.
    static let groupRadiusMeters: CLLocationDistance = 50_000
    /// "Recent" activity, for choosing the group.
    static let recentWindow: TimeInterval = 30 * 24 * 3600
    /// In view already from this many posts: no move.
    static let enoughInView = 3
    /// Never closer than the street (`MapEdgeZoomScale`'s Street stop).
    static let streetZoom = 16.5
    /// A lone post is centred at the city (`MapEdgeZoomScale`'s City stop).
    static let cityZoom = 10.5
    /// The room left around a framed group, as a share of its size, so the
    /// outermost posts are not on the band's very edge.
    static let groupMargin = 0.15
    /// The farthest a selection zooms out from where the map is before it
    /// flies instead: 4 zoom levels. Past it the posts are not "around here".
    static let maxZoomOut = 16.0
    /// The room a zoom out leaves past the farthest post it takes in.
    static let zoomOutMargin = 0.12

    /// The decision for `posts`, the map showing `visible` (the band the
    /// chrome leaves, in map points), in a view of `size` with the chrome's
    /// `insets`.
    /// `view`: the whole view's visible rect, which a zoom out scales about
    /// the band's centre; nil, no zoom out (straight to the flight).
    static func decide(
        posts: [MapAuthorPost], visible: MapRect, size: CGSize, insets: UIEdgeInsets, now: Date,
        view: MapRect? = nil
    ) -> MapAuthorFlight {
        guard !posts.isEmpty else { return .noPosts }
        let inView = posts.filter { visible.contains(MapPoint($0.coordinate)) }.count
        if inView >= min(enoughInView, posts.count) { return .stay }
        if let view, let wider = zoomedOut(posts, band: visible, view: view) { return .fly(wider) }
        guard let group = mostActiveGroup(posts, now: now) else { return .noPosts }
        return .fly(frame(group.map(\.coordinate), size: size, insets: insets))
    }

    /// The whole view zoomed out about the band's centre, just far enough
    /// for the band to take in `enoughInView` of `posts` (all of them with
    /// fewer), with `zoomOutMargin`; nil past `maxZoomOut` or the world.
    static func zoomedOut(_ posts: [MapAuthorPost], band: MapRect, view: MapRect) -> MapRect? {
        guard band.width > 0, band.height > 0, !posts.isEmpty else { return nil }
        let centre = (x: band.x + band.width / 2, y: band.y + band.height / 2)
        let reach = posts.map { post -> Double in
            let point = MapPoint(post.coordinate)
            return max(abs(point.x - centre.x) / (band.width / 2), abs(point.y - centre.y) / (band.height / 2))
        }.sorted()
        let wanted = min(enoughInView, posts.count)
        let factor = max(1, reach[wanted - 1] * (1 + zoomOutMargin))
        guard factor <= maxZoomOut, view.width * factor <= WebMercator.worldSide else { return nil }
        return MapRect(
            x: centre.x - (centre.x - view.x) * factor, y: centre.y - (centre.y - view.y) * factor,
            width: view.width * factor, height: view.height * factor
        )
    }

    /// The posts grouped by proximity: each post joins the first group whose
    /// first post stands within `groupRadiusMeters`, newest posts first, so
    /// a group grows around where the person posts now.
    static func groups(_ posts: [MapAuthorPost]) -> [[MapAuthorPost]] {
        var groups: [[MapAuthorPost]] = []
        for post in posts.sorted(by: { $0.publishedAt > $1.publishedAt }) {
            let location = CLLocation(latitude: post.latitude, longitude: post.longitude)
            if let index = groups.firstIndex(where: { group in
                let seed = group[0]
                return location.distance(from: CLLocation(latitude: seed.latitude, longitude: seed.longitude))
                    <= groupRadiusMeters
            }) {
                groups[index].append(post)
            } else {
                groups.append([post])
            }
        }
        return groups
    }

    /// The group with the most posts in the last 30 days; with none recent
    /// anywhere, the largest. A tie goes to the group posted in last.
    static func mostActiveGroup(_ posts: [MapAuthorPost], now: Date) -> [MapAuthorPost]? {
        let cutoff = now.addingTimeInterval(-recentWindow)
        let scored = groups(posts).map { group in
            (group: group,
             recent: group.filter { $0.publishedAt >= cutoff }.count,
             latest: group.map(\.publishedAt).max() ?? .distantPast)
        }
        return scored.max { lhs, rhs in
            if lhs.recent != rhs.recent { return lhs.recent < rhs.recent }
            if lhs.group.count != rhs.group.count { return lhs.group.count < rhs.group.count }
            return lhs.latest < rhs.latest
        }?.group
    }

    /// Map points per screen point at `zoom` (Mapbox's 512-point tiles).
    static func scale(atZoom zoom: Double) -> Double {
        WebMercator.worldSide / (512 * exp2(zoom))
    }

    /// The visible rect that frames `coordinates` in the band `insets` leave
    /// of `size`: a lone post centred at the city, a group fitted with a
    /// margin, and never closer than the street.
    static func frame(_ coordinates: [CLLocationCoordinate2D], size: CGSize, insets: UIEdgeInsets) -> MapRect {
        let points = coordinates.map(MapPoint.init)
        let band = CGSize(
            width: max(size.width - insets.left - insets.right, 1),
            height: max(size.height - insets.top - insets.bottom, 1)
        )
        let minX = points.map(\.x).min() ?? 0, maxX = points.map(\.x).max() ?? 0
        let minY = points.map(\.y).min() ?? 0, maxY = points.map(\.y).max() ?? 0
        let scale: Double
        if points.count == 1 {
            scale = Self.scale(atZoom: cityZoom)
        } else {
            let fit = max(
                (maxX - minX) * (1 + 2 * groupMargin) / band.width,
                (maxY - minY) * (1 + 2 * groupMargin) / band.height
            )
            scale = max(fit, Self.scale(atZoom: streetZoom))
        }
        let midX = (minX + maxX) / 2, midY = (minY + maxY) / 2
        return MapRect(
            x: midX - (insets.left + band.width / 2) * scale,
            y: midY - (insets.top + band.height / 2) * scale,
            width: size.width * scale, height: size.height * scale
        )
    }

    /// The visible rect centred on a place at the street, in the band.
    static func frame(place coordinate: CLLocationCoordinate2D, size: CGSize, insets: UIEdgeInsets) -> MapRect {
        let point = MapPoint(coordinate)
        let band = CGSize(
            width: max(size.width - insets.left - insets.right, 1),
            height: max(size.height - insets.top - insets.bottom, 1)
        )
        let scale = Self.scale(atZoom: streetZoom)
        return MapRect(
            x: point.x - (insets.left + band.width / 2) * scale,
            y: point.y - (insets.top + band.height / 2) * scale,
            width: size.width * scale, height: size.height * scale
        )
    }

    /// The part of `rect` (the whole view's) the chrome leaves: what counts
    /// as "in view".
    static func band(of rect: MapRect, size: CGSize, insets: UIEdgeInsets) -> MapRect {
        guard size.width > 0, size.height > 0 else { return rect }
        let sx = rect.width / size.width, sy = rect.height / size.height
        return MapRect(
            x: rect.x + insets.left * sx, y: rect.y + insets.top * sy,
            width: max(rect.width - (insets.left + insets.right) * sx, 0),
            height: max(rect.height - (insets.top + insets.bottom) * sy, 0)
        )
    }
}
