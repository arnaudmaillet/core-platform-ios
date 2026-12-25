import CoreModels
import Testing

/// Where the app stands, said to all that plays (#3175).
@MainActor
struct AppActivityTests {
    private final class Player { var moves: [[AppActivity.State]] = [] }

    @Test func eachChangeIsToldOnceWithWhereItComesFrom() {
        let activity = AppActivity(), player = Player()
        activity.follow(player) { [weak player] in player?.moves.append([$0, $1]) }
        #expect(activity.isActive)
        activity.move(to: .inactive)
        activity.move(to: .inactive)
        activity.move(to: .background)
        activity.move(to: .inactive)
        activity.move(to: .active)
        #expect(player.moves == [
            [.active, .inactive], [.inactive, .background], [.background, .inactive], [.inactive, .active],
        ])
    }

    @Test func aFollowerGoneOrTakenOffIsToldNothing() {
        let activity = AppActivity(), player = Player()
        activity.follow(player) { [weak player] in player?.moves.append([$0, $1]) }
        activity.unfollow(player)
        activity.move(to: .background)
        #expect(player.moves.isEmpty)
    }
}
