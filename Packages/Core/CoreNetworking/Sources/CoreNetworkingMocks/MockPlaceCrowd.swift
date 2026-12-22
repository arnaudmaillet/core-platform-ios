import CoreModels
import Foundation

/// Tokyo's crowd (#3101): 1,200 more posts there, so one city holds over a
/// thousand and "1.2K" is seen on the map's label (#3103).
///
/// They are in Tokyo's and Japan's pages and in their counts, and on no
/// tile: as on the fleet, a tile answers with an area's best-ranked posts
/// only, and the page is where the rest is reached. Each is a post of the
/// corpus under an id of its own, made when it is asked for, so the feeds,
/// the profiles and the seed's order never see them.
enum MockPlaceCrowd {
    static let postIDPrefix = "post-crowd-"
    static let count = 1_200
    static let cityID = "city:tokyo"

    /// The crowd's posts, all within the last two days — inside the map's
    /// recent window (#2980). Empty for a corpus with no world in it.
    static func posts(in dataset: MockSocialDataset) -> [MockSocialDataset.PostRecord] {
        guard dataset.posts.last?.postID.hasPrefix(MockWorldSeed.postIDPrefix) == true else { return [] }
        return (0..<count).compactMap { post(at: $0, in: dataset) }
    }

    /// The crowd's post `postID` names, if it is one.
    static func post(for postID: String, in dataset: MockSocialDataset) -> MockSocialDataset.PostRecord? {
        guard postID.hasPrefix(postIDPrefix), let index = Int(postID.dropFirst(postIDPrefix.count)),
              (0..<count).contains(index) else { return nil }
        return post(at: index, in: dataset)
    }

    private static func post(at index: Int, in dataset: MockSocialDataset) -> MockSocialDataset.PostRecord? {
        guard !dataset.posts.isEmpty else { return nil }
        let model = dataset.posts[index % dataset.posts.count]
        return MockSocialDataset.PostRecord(
            postID: String(format: "\(postIDPrefix)%04d", index),
            authorProfileID: model.authorProfileID,
            caption: model.caption,
            media: model.media,
            publishedAtMS: MockSocialDataset.launchMS - Int64(index + 1) * 2 * MockSocialDataset.Ages.minute,
            parentID: ""
        )
    }
}

extension MockSocialDataset {
    /// One of Tokyo's crowd, by its id (`MockPlaceCrowd`).
    func crowdPost(_ postID: String) -> PostRecord? {
        MockPlaceCrowd.post(for: postID, in: self)
    }
}
