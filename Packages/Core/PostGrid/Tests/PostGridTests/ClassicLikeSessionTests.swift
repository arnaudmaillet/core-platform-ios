import CoreModels
import CoreStorage
import DesignSystem
import Testing
import UIKit
@testable import PostGrid

/// The economy paused (#3095): the ONE stake session, handed the free likes
/// in the wallet's place, likes and takes back with no word of a stake. The
/// other switch position is `StakeSessionTests` and
/// `StakeSessionLikeToggleTests`, on the wallet, unchanged.
@MainActor
@Suite(.serialized)
struct ClassicLikeSessionTests {
    private let post = PostID("post-1")
    private var key: String { post.rawValue }

    private struct Likes {
        let store: ClassicLikeStore
        let wallet: WalletStore
        let outbox: LikeOutbox
    }

    private static func likes(balance: Int = 0, reachesServer: Bool = true) -> Likes {
        let name = "classic-session-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let scope = StorageScope(owner: .member(account: "acct-1", profile: "prof-1"))
        let wallet = WalletStore(
            defaults: defaults, scope: scope, launchArguments: ["-wallet-balance", "\(balance)"]
        )
        let outbox = LikeOutbox(defaults: defaults, key: ClassicLikeStore.outboxKey, scope: scope)
        let store = ClassicLikeStore(
            wallet: wallet, outbox: outbox, reachesServer: reachesServer, scope: scope, defaults: defaults
        )
        return Likes(store: store, wallet: wallet, outbox: outbox)
    }

    /// A screen in a visible window, taken down within the test (TEST_TRAPS).
    private func hosting(_ body: (UIViewController) throws -> Void) rethrows {
        let screen = UIViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.rootViewController = screen
        window.isHidden = false
        window.layoutIfNeeded()
        defer {
            window.rootViewController = nil
            window.subviews.forEach { $0.removeFromSuperview() }
            window.isHidden = true
            window.layoutIfNeeded()
        }
        try body(screen)
    }

    private static func toasts(on screen: UIViewController) -> [ToastView] {
        screen.view.subviews.compactMap { $0 as? ToastView }.filter { !$0.isDismissing }
    }

    /// At a balance of 0: liked, then not; the like's haptic, then the
    /// lighter one; no "+1", no "−1", no toast; the balance never moves.
    @Test func aTapLikesAndASecondTakesItBackWithNothingSpent() {
        let likes = Self.likes()
        hosting { screen in
            let control = RecordingControl()
            screen.view.addSubview(control)
            let stakes = StakeSession(wallet: likes.store)
            #expect(stakes.togglesLike && !stakes.chargesLikes)
            stakes.bind(control, to: post)
            control.calls.removeAll()

            #expect(HapticRecorder.recording { stakes.stake(.likes(1), on: post, from: control) } == [.commit])
            #expect(likes.store.isLiked(key) && likes.wallet.balance == 0)
            #expect(HapticRecorder.recording { stakes.stake(.likes(1), on: post, from: control) } == [.takeBack])
            #expect(!likes.store.isLiked(key) && likes.wallet.balance == 0)

            #expect(control.calls == [
                .show(total: 1, undoable: 1, animated: true), .show(total: 0, undoable: 0, animated: true)
            ])
            #expect(Self.toasts(on: screen).isEmpty)
            #expect(likes.outbox.batches.isEmpty)
        }
    }

    /// Rapid taps settle on the last one, one like at most.
    @Test func rapidTapsSettleOnTheLastTap() {
        let likes = Self.likes()
        hosting { screen in
            let control = RecordingControl()
            screen.view.addSubview(control)
            let stakes = StakeSession(wallet: likes.store)
            stakes.bind(control, to: post)
            for _ in 0..<7 { stakes.stake(.likes(1), on: post, from: control) }
            #expect(likes.store.isLiked(key))
            #expect(likes.outbox.batches.map(\.likes) == [1])
            stakes.end()
            #expect(likes.outbox.batches.map(\.isSealed) == [true], "the surface's end did not send the like")
        }
    }

    /// Two controls on one post agree, whichever was tapped, whichever
    /// session it is bound through.
    @Test func everySurfaceShowingThePostFollows() {
        let likes = Self.likes()
        hosting { screen in
            let tapped = RecordingControl(), other = RecordingControl()
            [tapped, other].forEach(screen.view.addSubview)
            let page = StakeSession(wallet: likes.store), card = StakeSession(wallet: likes.store)
            page.bind(tapped, to: post)
            card.bind(other, to: post)
            page.stake(.likes(1), on: post, from: tapped)
            #expect(other.calls.last == .show(total: 1, undoable: 0, animated: false))
            page.stake(.likes(1), on: post, from: tapped)
            #expect(other.calls.last == .show(total: 0, undoable: 0, animated: false))
        }
    }

    /// No menu, no shot, no amounts; the card's ♥ row is the like itself.
    @Test func nothingOffersAStake() throws {
        let likes = Self.likes()
        let anchor = UIView()
        let stakes = StakeSession(wallet: likes.store)
        #expect(stakes.menu(for: post, from: anchor) == nil)
        #expect(!stakes.menuState(for: post).chargesLikes)

        let saves = PostBookmarkStore(
            defaults: try #require(UserDefaults(suiteName: "classic-\(UUID().uuidString)")),
            scope: StorageScope()
        )
        let cards = PostCardStaking(wallet: likes.store, saves: saves)
        let cell = PostGridListRowCell(frame: CGRect(x: 0, y: 0, width: 390, height: 200))
        cards.bind(cell, to: post)
        #expect(cell.stakeMenu == nil, "the chip's long press still raises the amounts")
        guard case .toggleLike(false, let perform)? = cards.menuRow(for: post, from: anchor) else {
            Issue.record("the menu's ♥ is not the like itself")
            return
        }
        perform()
        #expect(likes.store.isLiked(key))
        #expect(cards.menuRow(for: post, from: anchor)?.title == "Liked")
    }

    /// The fleet takes no free like yet (backend#1013): the heart shakes,
    /// the screen says why, nothing fills, nothing is spent.
    @Test func whereNoLikeCanBeSavedTheTapSaysSo() {
        let likes = Self.likes(balance: 250, reachesServer: false)
        hosting { screen in
            let control = RecordingControl()
            screen.view.addSubview(control)
            let stakes = StakeSession(wallet: likes.store)
            stakes.bind(control, to: post)
            control.calls.removeAll()

            #expect(HapticRecorder.recording { stakes.stake(.likes(1), on: post, from: control) } == [.error])

            #expect(control.calls == [.refusal])
            #expect(!likes.store.isLiked(key) && likes.wallet.balance == 250)
            #expect(Self.toasts(on: screen).count == 1, "nothing says why the like was refused")
        }
    }
}
