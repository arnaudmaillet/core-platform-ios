#if MOCK_BACKEND
import AuthInterface
import CoreModels
import CoreNetworkingMocks
import CoreStorage
import Feed
import Foundation

/// The take-back of a committed like (#3084, one like per viewer under
/// `-reaction-toggle`), against the mock backend's wallet: no contract
/// carries one yet (backend#1012), so the mock's is reached directly, as the
/// notifications' clear is. Mock builds only; the fleet's plugs into
/// `LikeTakingBack` once wallet.v1 has the RPC.
///
/// As `WalletLikeStaking` does, a batch goes only as the account that made
/// it: another account's waits for its owner (`LikeStakeNotNow`).
struct MockLikeTakeBack: LikeTakingBack {
    let wallet: MockWalletService
    let viewer: any ViewerProviding

    func takeBack(_ batch: LikeOutbox.Batch) async throws -> Int {
        guard case .member(let account, _) = await viewer.current() else { throw LikeStakeNotNow() }
        if let owner = batch.accountID, owner != account.rawValue { throw LikeStakeNotNow() }
        let target = switch batch.target {
        case .post(let id): "post:" + id
        case .comment(let id): "comment:" + id
        }
        return Int(wallet.takeBack(likes: Int64(batch.likes), account: batch.accountID ?? account.rawValue, target: target))
    }
}

extension AppContainer {
    /// The mock's take-back, in mock mode; nil on the fleet.
    func makeMockLikeTakeBack() -> (any LikeTakingBack)? {
        guard environment == .mock else { return nil }
        return MockLikeTakeBack(wallet: mockBackend.walletService, viewer: viewerSession)
    }
}
#endif
