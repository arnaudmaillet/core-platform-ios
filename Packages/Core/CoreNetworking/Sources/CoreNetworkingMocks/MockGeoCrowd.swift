import CoreContracts
import Foundation
import LaunchArguments

/// `-maps-mock-posts <n>`: `n` posts over one city (#3128, the load suite's
/// second level), up to 10,000 — what a real server may answer for a busy
/// view, which the corpus of a few hundred posts never shows.
///
/// Each post is one of the corpus's, under its own id (`<id>#<index>`), at a
/// point drawn from its index alone: the field stands still while the map
/// moves, where `-maps-mock-density` spreads its copies over the view asked
/// for and moves them at every pan. No Top-K cut.
enum MockGeoCrowd {
    static let count: Int? = LaunchArgument.mapsMockPosts.intValue().map { max(1, min($0, 10_000)) }

    /// The field's middle (Paris) and its half height and half width, in
    /// degrees: one screen of an iPhone at zoom 11.
    static let centre = (lat: 48.8566, lng: 2.3522)
    static let reach = (lat: 0.18, lng: 0.13)

    /// Where post `index` stands. Pure: the same point every time.
    static func point(_ index: Int) -> (lat: Double, lng: Double) {
        (centre.lat + (unit(index, salt: 1) * 2 - 1) * reach.lat, centre.lng + (unit(index, salt: 2) * 2 - 1) * reach.lng)
    }

    /// The crowd's pins inside `viewport`: `posts` over and over, each
    /// copy its own post.
    static func pins(
        count: Int, posts: [MockSocialDataset.PostRecord], in viewport: GeoDiscovery_V1_Viewport,
        thumbnail: (MockSocialDataset.PostRecord) -> String
    ) -> [GeoDiscovery_V1_RadarPin] {
        guard !posts.isEmpty else { return [] }
        return (0..<count).compactMap { index in
            let (lat, lng) = point(index)
            guard lat >= viewport.swLat, lat <= viewport.neLat, lng >= viewport.swLng, lng <= viewport.neLng else {
                return nil
            }
            let post = posts[index % posts.count]
            var pin = GeoDiscovery_V1_RadarPin()
            pin.postID = index < posts.count ? post.postID : "\(post.postID)#\(index)"
            pin.lat = lat
            pin.lng = lng
            pin.thumbnailURL = thumbnail(post)
            return pin
        }
    }

    /// A number in 0..<1 from `index` (SplitMix64).
    private static func unit(_ index: Int, salt: UInt64) -> Double {
        var mixed = (UInt64(index) &+ 1) &* 0x9E37_79B9_7F4A_7C15 &+ salt &* 0xD1B5_4A32_D192_ED03
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return Double((mixed ^ (mixed >> 31)) >> 11) / Double(1 << 53)
    }
}
