import CoreModels

extension FeedViewModel {
    /// What moderation imposes on one of the viewer's own posts (#3112); nil
    /// for anyone else's, which the store never holds (`OwnPostStandings`).
    func standing(of id: PostID) -> PostStanding? { entities.post(id)?.standing }
}
