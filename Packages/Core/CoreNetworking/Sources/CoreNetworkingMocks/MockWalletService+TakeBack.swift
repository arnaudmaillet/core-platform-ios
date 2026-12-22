import CoreContracts
import Foundation

/// A committed like taken back (#3084, one like per viewer under
/// `-reaction-toggle`): the mock's stand-in for the take-back the fleet does
/// not have yet (backend#1012). No contract carries it, so the app's mock
/// calls it directly (`App/Composition/MockBackend/MockLikeTakeBack.swift`).
///
/// The account's likes on the target come back to its balance, its position
/// shrinks or goes, the target's count drops by what it counted of them, and
/// the history keeps the move as a stake given back. Never more than the
/// position holds, so a replayed take-back gives nothing twice.
extension MockWalletService {
    /// Takes up to `likes` of `account`'s likes on `target` ("post:<id>",
    /// "comment:<id>") back; answers how many came back.
    @discardableResult
    public func takeBack(likes: Int64, account: String, target: String) -> Int64 {
        lock.withLock {
            var wallet = accountLocked(account)
            var positions = wallet.positions ?? []
            guard let index = positions.firstIndex(where: { $0.target == target }) else { return 0 }
            let taken = min(max(0, likes), positions[index].likes)
            guard taken > 0 else { return 0 }
            wallet.likes += taken
            wallet.likesSpent = max(0, wallet.likesSpent - taken)
            wallet.record(.stake, likes: taken, at: now(), ref: target)
            positions[index].likes -= taken
            if positions[index].likes <= 0 { positions.remove(at: index) }
            wallet.positions = positions
            accounts[account] = wallet
            // The demo positions were never counted (`demoPositions`).
            let counted = min(taken, store.myLikes(account: account, target: target))
            if counted > 0 { store.takeBack(counted, account: account, target: target) }
            return taken
        }
    }
}

extension MockCounterStore {
    /// `likes` of the account's off the target: its total and the target's
    /// count both drop; a post it holds nothing on any more leaves its
    /// liked posts (#411).
    func takeBack(_ likes: Int64, account: String, target: String) {
        let left = stake(-likes, account: account, target: target)
        guard left <= 0, target.hasPrefix("post:") else { return }
        let id = String(target.dropFirst(5))
        lock.withLock { likedPostsInOrder[account]?.removeAll { $0 == id } }
    }
}
