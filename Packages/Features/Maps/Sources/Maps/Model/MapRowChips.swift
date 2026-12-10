import CoreLocation
import Foundation

/// One chip of the folded row (#2813): "All · 14", then one per place the
/// person has posted in, "France · 8". A tap flies the camera to its posts.
struct MapRowChip: Equatable {
    /// "all", or the place's key (a country's code).
    let id: String
    let title: String
    let posts: [MapAuthorPost]
    var count: Int { posts.count }
    /// What the chip reads: "France · 8".
    var label: String { "\(title) · \(count)" }

    static let allID = "all"
}

/// The folded row's chips from a person's map posts (#2813). Pure.
///
/// **By country for now**: the client places a post in a country
/// (`CountryAtlas`), but no post carries its city — a city chip needs the
/// place's name from the backend (asked with the author's posts,
/// arnaudmaillet/core-platform-backend#999).
enum MapRowChips {
    /// "All" first, then each place, the one posted in most recently first;
    /// a post in no place (the open sea) counts in "All" only. No posts: no
    /// chips.
    static func make(
        _ posts: [MapAuthorPost], place: (MapAuthorPost) -> (id: String, name: String)?
    ) -> [MapRowChip] {
        guard !posts.isEmpty else { return [] }
        var groups: [String: (name: String, posts: [MapAuthorPost])] = [:]
        for post in posts {
            guard let place = place(post) else { continue }
            groups[place.id, default: (place.name, [])].posts.append(post)
        }
        let latest = { (posts: [MapAuthorPost]) in posts.map(\.publishedAt).max() ?? .distantPast }
        let places = groups.sorted { lhs, rhs in
            let (left, right) = (latest(lhs.value.posts), latest(rhs.value.posts))
            return left != right ? left > right : lhs.key < rhs.key
        }
        return [MapRowChip(id: MapRowChip.allID, title: "All", posts: posts)]
            + places.map { MapRowChip(id: $0.key, title: $0.value.name, posts: $0.value.posts) }
    }

    /// A post's country, from the bundled outlines.
    static func country(of post: MapAuthorPost) -> (id: String, name: String)? {
        CountryAtlas.shared.country(containing: post.coordinate).map { ($0.code, $0.name) }
    }
}
