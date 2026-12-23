#if MOCK_BACKEND
import AuthInterface
import CoreModels
import CoreNetworkingMocks
import CoreStorage
import Feed
import Foundation

/// The free likes (#3095, the economy paused) against the mock backend: no
/// contract carries one yet (backend#1013), so the mock's is reached
/// directly, as `MockLikeTakeBack` does. Mock builds only; the fleet's plugs
/// into `LikeStaking` and `LikeTakingBack` once it exists.
///
/// A batch goes only as the account that made it: another account's waits
/// for its owner (`LikeStakeNotNow`).
struct MockClassicLikes: LikeStaking, LikeTakingBack {
    let likes: MockWalletService
    let viewer: any ViewerProviding

    func stake(_ batch: LikeOutbox.Batch) async throws -> LikeStakeAnswer {
        let account = try await account(for: batch)
        guard likes.like(Self.target(of: batch), account: account) else {
            return LikeStakeAnswer(outcome: .targetNotStakeable, spent: 0, myTotal: 0)
        }
        // `spent` counts likes given, never points: one, even on a repeat.
        return LikeStakeAnswer(outcome: .staked, spent: 1, myTotal: 1)
    }

    func takeBack(_ batch: LikeOutbox.Batch) async throws -> Int {
        let account = try await account(for: batch)
        return Int(likes.unlike(Self.target(of: batch), account: account))
    }

    private func account(for batch: LikeOutbox.Batch) async throws -> String {
        guard case .member(let account, _) = await viewer.current() else { throw LikeStakeNotNow() }
        if let owner = batch.accountID, owner != account.rawValue { throw LikeStakeNotNow() }
        return account.rawValue
    }

    static func target(of batch: LikeOutbox.Batch) -> String {
        switch batch.target {
        case .post(let id): "post:" + id
        case .comment(let id): "comment:" + id
        }
    }
}

extension AppContainer {
    /// The mock's free likes, in mock mode; nil on the fleet.
    func makeMockClassicLikes() -> MockClassicLikes? {
        guard environment == .mock else { return nil }
        return MockClassicLikes(likes: mockBackend.walletService, viewer: viewerSession)
    }
}
#endif
