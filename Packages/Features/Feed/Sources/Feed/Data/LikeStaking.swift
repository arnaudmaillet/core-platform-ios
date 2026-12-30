import AuthInterface
import CoreContracts
import CoreModels
import CoreNetworking
import CoreStorage
import Foundation
import SwiftProtobuf
import UIKit

/// How a batch of likes reaches the server (#676): `wallet.v1.WalletService/
/// Stake`. A like is a point; taking one back is `LikeTakingBack`'s.
public protocol LikeStaking: Sendable {
    /// Commits one batch. Throws on a transport failure — the batch is then
    /// retried with the same key; any answer, refusals included, is final.
    func stake(_ batch: LikeOutbox.Batch) async throws -> LikeStakeAnswer
}

/// How a committed like is taken back on the server (#3084, one like per
/// viewer under `-reaction-toggle`): a post's like from the outbox's take-back
/// batch (`LikeOutbox.recordTakeBack`), a comment's at once.
///
/// ⚠️ THE FLEET HAS NO TAKE-BACK YET (backend#1012): the mock backend's is the
/// only one (`App/Composition/MockBackend`). Without one, the composition
/// root says so to the wallet (`WalletStore.takesBackCommittedLikes` false)
/// and to the comments (`FeedRepository`), and a committed like stays: only
/// the taps still inside their undo window come back. A real one plugs in
/// here, the wallet's take-back RPC, with the batch's key.
public protocol LikeTakingBack: Sendable {
    /// Takes up to `batch.likes` of the viewer's likes on `batch.target`
    /// back; answers how many came back (0: none were held), and holds none
    /// of them after. Throws on a transport failure — the batch is then
    /// retried with the same key — and `LikeStakeRejected` on a refusal,
    /// the like still held.
    func takeBack(_ batch: LikeOutbox.Batch) async throws -> Int
}

/// The server's word on a batch.
public struct LikeStakeAnswer: Equatable, Sendable {
    public enum Outcome: Equatable, Sendable {
        /// `spent` points went on the target — maybe fewer than asked,
        /// clamped to its room (250 per account), the balance or the hour's
        /// room (1,000).
        case staked
        case insufficientBalance
        case targetNotStakeable
        case rateLimited
        case targetCapReached
        case noStakeShots
        case shotDoesNotFit
        /// The first tap was over 24 h ago: nothing spent.
        case expired
        /// One's own post or comment.
        case ownContent
        /// From a newer server.
        case unknown
    }

    public let outcome: Outcome
    public let spent: Int
    /// The account's points on the target after this batch: what fills the
    /// heart.
    public let myTotal: Int

    public init(outcome: Outcome, spent: Int, myTotal: Int) {
        self.outcome = outcome
        self.spent = spent
        self.myTotal = myTotal
    }
}

/// A stake the server will never take, however often it is sent (#796): the
/// request itself is wrong (a target that is gone, an argument refused). Its
/// batch leaves the outbox and its likes go back, rather than holding every
/// batch behind it.
public struct LikeStakeRejected: Error, Equatable, Sendable {
    public let reason: String
    public init(reason: String) { self.reason = reason }
}

/// No take-back reaches the server (#3084, backend#1012): a committed like
/// stays.
public struct LikeTakeBackUnavailable: Error, Equatable, Sendable {
    public init() {}
}

/// A batch that cannot go AS THE CURRENT VIEWER (#796): signed out, or taken
/// by another account. It stays queued for its own account's return, and
/// holds nothing behind it.
///
/// ⚠️ NEVER DROPPED: the outbox is one list for every account while the
/// wallet follows whoever is signed in. Dropping refunded into the wrong
/// wallet (or none), and a session that expired lost likes the user still
/// sees filled once they sign back in.
public struct LikeStakeNotNow: Error, Equatable, Sendable {
    public init() {}
}

/// `LikeStaking` over the edge, as the signed-in account.
public actor WalletLikeStaking: LikeStaking {
    private let walletClient: any Wallet_V1_WalletServiceClientInterface
    private let viewer: any ViewerProviding

    public init(walletClient: any Wallet_V1_WalletServiceClientInterface, viewer: any ViewerProviding) {
        self.walletClient = walletClient
        self.viewer = viewer
    }

    public func stake(_ batch: LikeOutbox.Batch) async throws -> LikeStakeAnswer {
        guard case .member(let account, _) = await viewer.current() else {
            throw LikeStakeNotNow()
        }
        // Another account's batch, sent with this one's token, is refused as
        // "may not act as the requested account" — wait for its owner.
        if let owner = batch.accountID, owner != account.rawValue {
            throw LikeStakeNotNow()
        }
        var request = Wallet_V1_StakeRequest()
        request.accountID = batch.accountID ?? account.rawValue
        if let profile = batch.profileID {
            request.profileID = profile
        } else {
            request.profileID = try await viewer.activeProfileID().rawValue
        }
        switch batch.target {
        case .post(let id): request.postID = id
        case .comment(let id): request.commentID = id
        }
        if batch.usesStakeShot {
            request.useStakeShot = true
        } else {
            request.points = Int32(clamping: batch.likes)
        }
        request.idempotencyKey = batch.idempotencyKey
        request.firstTapAt = Google_Protobuf_Timestamp(date: batch.firstTapAt)
        let response = await walletClient.stake(request: request, headers: [:])
        if let error = response.error {
            // ⚠️ A REFUSAL IS NOT A LOST CONNECTION (#796): these codes answer
            // the same however often the batch is resent. `permissionDenied`
            // is not one of them: a profile created after the access token
            // was issued is refused until the next refresh.
            switch error.code {
            case .invalidArgument, .notFound, .alreadyExists,
                 .failedPrecondition, .outOfRange, .unimplemented:
                throw LikeStakeRejected(reason: error.message ?? "code \(error.code)")
            default:
                throw FeedError.transport(message: error.message ?? "code \(error.code)", failure: NetworkFailure(error))
            }
        }
        guard let message = response.message else {
            throw FeedError.transport(message: "empty stake response")
        }
        return LikeStakeAnswer(
            outcome: Self.outcome(message.outcome),
            spent: Int(message.spent),
            myTotal: Int(message.myTotal)
        )
    }

    static func outcome(_ outcome: Wallet_V1_StakeOutcome) -> LikeStakeAnswer.Outcome {
        switch outcome {
        case .staked: .staked
        case .insufficientBalance: .insufficientBalance
        case .targetNotStakeable: .targetNotStakeable
        case .rateLimited: .rateLimited
        case .targetCapReached: .targetCapReached
        case .noStakeShots: .noStakeShots
        case .shotDoesNotFit: .shotDoesNotFit
        case .expired: .expired
        case .ownContent: .ownContent
        default: .unknown
        }
    }
}

/// Commits the like outbox (#676): each batch once it falls due — 10 s
/// after its last tap, when the viewer moves on from the post, when the app
/// goes to the background — retried with its key after a lost connection,
/// and settled against the local wallet when answered: what the server did
/// not spend goes back to the balance.
@MainActor
public final class LikeOutboxSender {
    private let outbox: LikeOutbox
    private let wallet: any WalletStaking
    private let staking: any LikeStaking
    /// Where a take-back batch goes (#3084); nil: none reaches the server,
    /// and a take-back queued anyway is answered "none came back".
    private let takingBack: (any LikeTakingBack)?
    /// Waits after a failed commit, the last repeated.
    private let retryDelays: [TimeInterval]
    private(set) var failures = 0
    private var isSending = false
    private var timer: Timer?
    /// Removed with the sender (the token bag's deinit, not a main-actor one).
    private let observers = NotificationTokens()
    /// The outbox's changes, heard from `start()` for the sender's lifetime.
    private var outboxObservation: StoreObservation?
    /// Told, on the main actor, when likes a batch asked for came back to the
    /// balance (#1775; #2376: was the `likesGivenBack` notification). The app
    /// says so over whatever screen is on top.
    public var onLikesGivenBack: (@MainActor (LikesGivenBack) -> Void)?
    /// Whose recoveries flush the outbox; read by `start()`. Tests hand in
    /// their own — ⚠️ never flip `.shared`, other suites listen to it.
    var connectivity: ConnectivityMonitor = .shared

    public init(
        outbox: LikeOutbox, wallet: any WalletStaking, staking: any LikeStaking,
        takingBack: (any LikeTakingBack)? = nil, retryDelays: [TimeInterval] = [2, 5, 15, 60]
    ) {
        self.outbox = outbox
        self.wallet = wallet
        self.staking = staking
        self.takingBack = takingBack
        self.retryDelays = retryDelays
    }

    /// Starts committing: now for anything left from before, then whenever
    /// a batch falls due.
    public func start() {
        let center = NotificationCenter.default
        outboxObservation = outbox.changes.observeOnMain { [weak self] in
            self?.schedule()
        }
        observers.replace(with: [
            center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.enterBackground() }
            },
            center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.schedule() }
            },
            // The network is back (#793): what failed while it was gone goes
            // now, not after its backoff.
            center.addObserver(
                forName: ConnectivityMonitor.didRecoverNotification, object: connectivity, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.failures = 0
                    self?.schedule()
                }
            }
        ])
        schedule()
    }

    /// The app is leaving: every open batch is committed, with a little time
    /// asked of the system to finish.
    private func enterBackground() {
        outbox.sealAll()
        let task = UIApplication.shared.beginBackgroundTask(withName: "likes.commit")
        Task { @MainActor in
            await flush()
            UIApplication.shared.endBackgroundTask(task)
        }
    }

    /// Arms the timer for the next due batch, or commits now.
    func schedule() {
        timer?.invalidate()
        timer = nil
        guard !isSending else { return }
        let batches = outbox.batches
        guard !batches.isEmpty else { return }
        if batches.contains(where: \.isSealed) {
            Task { @MainActor in await flush() }
            return
        }
        guard let due = outbox.nextDueDate else { return }
        let wait = max(0.05, due.timeIntervalSinceNow)
        timer = Timer.scheduledTimer(withTimeInterval: wait, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                Task { @MainActor in await self.flush() }
            }
        }
    }

    /// Commits every due batch, in order; stops at the first failure that a
    /// retry may cure and tries again after a growing wait.
    ///
    /// ⚠️ A BATCH THE SERVER REFUSES FOR GOOD LEAVES (#796). Every failure used
    /// to stop the flush and retry forever, so one batch that could never go
    /// (a deleted post, a refused argument) held every like queued behind it.
    /// It is dropped with its likes given back, and the flush moves on. A
    /// batch that only cannot go as the current viewer (`LikeStakeNotNow`)
    /// stays queued and is looked at again later, holding nothing.
    func flush() async {
        guard !isSending else { return }
        isSending = true
        var failed = false
        var parked = false
        for batch in outbox.takeDue() {
            do {
                if batch.takesBack {
                    try await takeBack(batch)
                    outbox.complete(batch.idempotencyKey)
                    settleTakeBack(batch, stillHeld: 0)
                } else {
                    let answer = try await staking.stake(batch)
                    outbox.complete(batch.idempotencyKey)
                    settle(batch, with: answer)
                }
                failures = 0
            } catch is LikeStakeRejected {
                outbox.complete(batch.idempotencyKey)
                if batch.takesBack {
                    settleTakeBack(batch, stillHeld: batch.likes)
                } else {
                    settle(batch, with: LikeStakeAnswer(outcome: .unknown, spent: 0, myTotal: 0))
                }
            } catch is LikeStakeNotNow {
                parked = true
            } catch {
                failed = true
                failures += 1
                break
            }
        }
        isSending = false
        if failed || parked {
            // ⚠️ A parked batch is sealed, and `schedule()` flushes at once
            // while a sealed batch waits — a busy loop. It is looked at again
            // after the longest wait, or with the next like.
            //
            // ⚠️ …but no later than the current account's next due batch
            // (#836): waiting the longest delay committed this viewer's likes
            // up to 60 s late instead of 10 s, behind someone else's batch.
            var delay = failed ? retryDelays[min(failures - 1, retryDelays.count - 1)] : retryDelays[retryDelays.count - 1]
            if !failed, let due = outbox.nextDueDate {
                delay = min(delay, max(0.05, due.timeIntervalSinceNow))
            }
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    Task { @MainActor in await self.flush() }
                }
            }
        } else {
            schedule()
        }
    }

    /// A take-back batch, through the server's take-back (#3084); with none,
    /// refused for good.
    private func takeBack(_ batch: LikeOutbox.Batch) async throws {
        guard let takingBack else { throw LikeStakeRejected(reason: "no take-back reaches the server (backend#1012)") }
        _ = try await takingBack.takeBack(batch)
    }

    /// An answered take-back leaves nothing on the post, whatever came back
    /// (the server held no more); a refused one leaves all of it, back on
    /// the device's stake, silently — the viewer's heart fills again (#3084).
    private func settleTakeBack(_ batch: LikeOutbox.Batch, stillHeld: Int) {
        guard case .post(let postID) = batch.target else { return }
        wallet.settleTakeBack(targetID: postID, asked: batch.likes, stillHeld: stillHeld)
    }

    /// What the server did not spend leaves the post's stake and returns to
    /// the balance: a clamp, a refusal, an expired batch.
    ///
    /// ⚠️ AND THE VIEWER IS TOLD (#1775). The heart emptied by itself, up to
    /// a minute after the taps, with no word: a final failure the viewer
    /// never heard of. `onLikesGivenBack` is told what came back and why;
    /// the app says so over whatever screen is on top.
    private func settle(_ batch: LikeOutbox.Batch, with answer: LikeStakeAnswer) {
        guard case .post(let postID) = batch.target else { return }
        let spent = answer.outcome == .staked ? answer.spent : 0
        wallet.settleCommittedStake(targetID: postID, asked: batch.likes, spent: spent)
        let back = batch.likes - spent
        guard back > 0 else { return }
        onLikesGivenBack?(LikesGivenBack(postID: postID, likes: back, outcome: answer.outcome))
    }
}

/// Likes that did not go, back in the balance (#1775): what the viewer is told.
public struct LikesGivenBack: Equatable, Sendable {
    public let postID: String
    public let likes: Int
    public let outcome: LikeStakeAnswer.Outcome

    public init(postID: String, likes: Int, outcome: LikeStakeAnswer.Outcome) {
        self.postID = postID
        self.likes = likes
        self.outcome = outcome
    }

    /// A like that did not land while likes are free (#3095): no amount, no
    /// balance, no limit to name.
    public static let freeLikeMessage = "Couldn't like this post. Try again."
    /// Reactions no one saved (#3216).
    public static let reactionMessage = "Couldn't react to this post. Try again."

    /// "2 likes didn't go through: you've liked a lot this hour. They're
    /// back in your balance."
    public var message: String {
        let count = likes == 1 ? "1 like" : "\(likes) likes"
        let why: String = switch outcome {
        case .staked: "\(count) didn't go through: the limit was reached"
        case .insufficientBalance: "\(count) didn't go through: not enough in your balance"
        case .rateLimited: "\(count) didn't go through: you've liked a lot this hour"
        case .targetCapReached: "\(count) didn't go through: you've given this post all you can"
        case .expired: "\(count) took too long to send"
        case .targetNotStakeable, .noStakeShots, .shotDoesNotFit, .ownContent, .unknown:
            "Couldn't like this post"
        }
        return why + ". " + (likes == 1 ? "It's" : "They're") + " back in your balance."
    }
}
