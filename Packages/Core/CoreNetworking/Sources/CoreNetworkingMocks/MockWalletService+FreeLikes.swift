import Foundation

/// A free like (#3095, the economy paused): what the mock answers for the
/// likes the fleet does not take yet (backend#1013). No contract carries it,
/// so the app's mock calls it directly
/// (`App/Composition/MockBackend/MockClassicLikes.swift`).
///
/// The rules asked of the server: one like per account and per target, given
/// or taken back, repeated without effect; no point moves, no limit, one's
/// own post included. The counts and the viewer's own likes are the counter
/// store's, so every read (`BatchGetLikes`, `counter.v1`, the liked posts)
/// follows. No wallet is opened for it.
extension MockWalletService {
    /// `account` likes `target` ("post:<id>", "comment:<id>"). False: a post
    /// it may not read (taken down, deleted, withheld).
    @discardableResult
    public func like(_ target: String, account: String) -> Bool {
        // Outside the lock, as `stake` asks it: the rule has locks of its own.
        if target.hasPrefix("post:"), !mayStakeOnPost(account, String(target.dropFirst(5))) { return false }
        lock.withLock {
            guard store.myLikes(account: account, target: target) == 0 else { return }
            store.stake(1, account: account, target: target)
        }
        return true
    }

    /// `account`'s like off `target`; answers how many went (0: none held).
    @discardableResult
    public func unlike(_ target: String, account: String) -> Int64 {
        lock.withLock {
            let held = store.myLikes(account: account, target: target)
            guard held > 0 else { return 0 }
            store.takeBack(held, account: account, target: target)
            return held
        }
    }
}
