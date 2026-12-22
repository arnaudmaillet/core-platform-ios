import CoreModels
import Foundation
import LaunchArguments

/// The map level each seeded post was published at (#3101): about 60 % at
/// their neighbourhood, 15 % precise, 12 % at their city, 5 % at their
/// country and 8 % not on the map.
///
/// Fixed by the post's place in the seed, so the same at every launch, and
/// DEALT rather than drawn: a hash gives the shares but leaves holes — no
/// country-level voice post, two city posts in Paris. Dealt group by group
/// (Paris, the European anchors, each featured country, the viewer's own,
/// the voice posts), every level is found in each.
///
/// ⚠️ **THE POSTS SEEDED TO SHOW SOMETHING ELSE STAY WHERE THEY STOOD:** the
/// venues and the lone videos, each city's most liked post (its face) and the
/// one-post countries are never off the map, nor at their city or country —
/// a face that left its street would take its own test with it.
enum MockPostMapLevels {
    /// 25 posts' worth. Coprime with the corpus's three-kind cycle, so every
    /// kind meets every level.
    static let deal: [PostPlacePrecision] = [
        .neighbourhood, .city, .precise, .neighbourhood, .offMap,
        .neighbourhood, .city, .precise, .neighbourhood, .country,
        .neighbourhood, .city, .offMap, .precise, .neighbourhood,
        .city, .neighbourhood, .precise, .neighbourhood, .offMap,
        .city, .neighbourhood, .country, .precise, .neighbourhood
    ]

    /// The five, for a group too small for `deal`: the viewer's nine posts,
    /// the nine voices.
    static let five: [PostPlacePrecision] = [.neighbourhood, .city, .precise, .country, .offMap]

    /// A featured country's posts, past each city's most liked.
    static let abroad: [PostPlacePrecision] = [.city, .precise, .country, .offMap, .neighbourhood]

    /// `-maps-mock-level <precise|neighbourhood|city|country|offMap>`: every
    /// seeded post at that level, to look at one at a time.
    static let forced: PostPlacePrecision? = LaunchArgument.mapsMockLevel.value()
        .flatMap(PostPlacePrecision.init(rawValue:))

    /// Every post's level, by id. `roles`: the posts that stand where they
    /// do to show something else. `travels`: whether the corpus's post at an
    /// index is one of the European anchors'.
    static func levels(
        of dataset: MockSocialDataset, roles: Set<String>, travels: (_ index: Int) -> Bool,
        forced: PostPlacePrecision? = Self.forced
    ) -> [String: PostPlacePrecision] {
        if let forced {
            return Dictionary(uniqueKeysWithValues: dataset.posts.map { ($0.postID, forced) })
        }
        var result = worldLevels()
        var paris = Hand(deal), europe = Hand(deal), mine = Hand(five), voices = Hand(five)
        var textRank = -1
        for (index, post) in dataset.posts.enumerated() where result[post.postID] == nil {
            if post.media == nil { textRank += 1 }
            if roles.contains(post.postID) {
                result[post.postID] = .neighbourhood
            } else if post.authorProfileID == MockSocialDataset.viewerProfileID {
                result[post.postID] = mine.next()
            } else if post.media == nil, MockSocialDataset.speaks(rank: textRank) {
                result[post.postID] = voices.next()
            } else {
                result[post.postID] = travels(index) ? europe.next() : paris.next()
            }
        }
        return result
    }

    /// The world seed's levels (`MockWorldSeed`), by post id.
    private static func worldLevels() -> [String: PostPlacePrecision] {
        let featured = Set(MockWorldSeed.featuredCountries.map(\.code))
        var hands: [String: Hand] = [:]
        var alone = 0
        var cities: Set<String> = []
        var result: [String: PostPlacePrecision] = [:]
        for placement in MockWorldSeed.placements {
            // A one-post country, or a disputed area's post: on the map at
            // every scale, one in six at its exact point.
            guard featured.contains(placement.countryCode) else {
                alone += 1
                result[placement.postID] = alone.isMultiple(of: 6) ? .precise : .neighbourhood
                continue
            }
            // Each city lists its most liked post first.
            guard !cities.insert(placement.cityPlaceID).inserted else {
                result[placement.postID] = .neighbourhood
                continue
            }
            result[placement.postID] = hands[placement.countryCode, default: Hand(abroad)].next()
        }
        return result
    }

    /// A deal of levels, gone round as often as there are posts.
    private struct Hand {
        private let cards: [PostPlacePrecision]
        private var dealt = 0

        init(_ cards: [PostPlacePrecision]) { self.cards = cards }

        mutating func next() -> PostPlacePrecision {
            defer { dealt += 1 }
            return cards[dealt % cards.count]
        }
    }
}
