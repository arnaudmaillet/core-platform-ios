import CoreModels
import CoreNavigation
import CoreStorage
import DesignSystem
import Testing
import UIKit
@testable import PostGrid

/// One like per viewer (#3084, `-reaction-toggle`), in the one stake
/// session: a tap gives the like with no toast (the owner, 2026-12-22), a
/// second takes it back — before the outbox sends it and after — rapid taps
/// settle on the last one, and off the flag every tap stakes, with its
/// toast, as before.
///
/// Every test runs in one main-actor turn: no toast's clock can fire in the
/// middle of one.
@MainActor
@Suite(.serialized)
struct StakeSessionLikeToggleTests {
    private let post = PostID("post-1")
    private var key: String { post.rawValue }

    /// A member's wallet with its outbox, as on a device.
    private static func memberWallet() -> (WalletStore, LikeOutbox) {
        let name = "stake-like-toggle-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let scope = StorageScope(owner: .member(account: "acct-1", profile: "prof-1"))
        let wallet = WalletStore(defaults: defaults, scope: scope)
        let outbox = LikeOutbox(defaults: defaults, scope: scope)
        wallet.likeOutbox = outbox
        return (wallet, outbox)
    }

    /// A screen in a visible window, whose toasts are drawn in its view;
    /// taken down within the test (TEST_TRAPS).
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

    /// Not liked: the tap likes — one like, whatever the control asked — with
    /// the like's haptic and its "+1", and no "Staked · Undo" toast: the
    /// next tap is the undo.
    @Test func aTapGivesOneLike() {
        let (wallet, _) = Self.memberWallet()
        let before = wallet.balance
        hosting { screen in
            let control = RecordingControl()
            screen.view.addSubview(control)
            let stakes = StakeSession(wallet: wallet, togglesLike: true)
            stakes.bind(control, to: post)
            control.calls.removeAll()

            let haptics = HapticRecorder.recording { stakes.stake(.likes(5), on: post, from: control) }

            #expect(haptics == [.commit])
            #expect(wallet.boostTotal(forTarget: key) == 1)
            #expect(wallet.balance == before - 1)
            #expect(control.calls == [.show(total: 1, undoable: 1, animated: true), .spend(1)])
            #expect(Self.toasts(on: screen).isEmpty, "a toggled like showed the Undo toast")
        }
    }

    /// Liked: the tap takes it back — the heart empties, the point is back,
    /// the lightest haptic (`takeBack`), no "−1", no toast, and nothing is
    /// sent.
    @Test func aSecondTapTakesTheLikeBack() {
        let (wallet, outbox) = Self.memberWallet()
        let before = wallet.balance
        hosting { screen in
            let control = RecordingControl()
            screen.view.addSubview(control)
            let stakes = StakeSession(wallet: wallet, togglesLike: true)
            stakes.bind(control, to: post)
            stakes.stake(.likes(1), on: post, from: control)
            control.calls.removeAll()

            let haptics = HapticRecorder.recording { stakes.stake(.likes(1), on: post, from: control) }

            #expect(haptics == [.takeBack])
            #expect(wallet.boostTotal(forTarget: key) == 0)
            #expect(wallet.balance == before)
            #expect(control.calls == [.show(total: 0, undoable: 0, animated: true)])
            #expect(Self.toasts(on: screen).isEmpty)
            #expect(outbox.batches.isEmpty, "a like taken back was still sent")
        }
    }

    /// Rapid taps never pile up: each settles before the next, the final
    /// state is the last tap's, and the post moves by one at most.
    @Test func rapidTapsSettleOnTheLastTap() {
        let (wallet, outbox) = Self.memberWallet()
        let before = wallet.balance
        hosting { screen in
            let control = RecordingControl()
            screen.view.addSubview(control)
            let stakes = StakeSession(wallet: wallet, togglesLike: true)
            stakes.bind(control, to: post)
            var totals: [Int] = []
            for _ in 0..<7 {
                stakes.stake(.likes(1), on: post, from: control)
                totals.append(wallet.boostTotal(forTarget: key))
            }

            #expect(totals == [1, 0, 1, 0, 1, 0, 1])
            #expect(wallet.balance == before - 1)
            #expect(outbox.batches.reduce(0) { $0 + $1.likes } == 1)
            stakes.stake(.likes(1), on: post, from: control)
            #expect(wallet.boostTotal(forTarget: key) == 0)
            #expect(wallet.balance == before)
        }
    }

    /// With no toast to commit it, the like is sent when the surface ends,
    /// as a burst whose toast found no screen is (#676).
    @Test func theSurfaceEndingSendsTheLike() {
        let (wallet, outbox) = Self.memberWallet()
        hosting { screen in
            let control = RecordingControl()
            screen.view.addSubview(control)
            let stakes = StakeSession(wallet: wallet, togglesLike: true)
            stakes.bind(control, to: post)
            stakes.stake(.likes(1), on: post, from: control)
            #expect(outbox.batches.map(\.isSealed) == [false])

            stakes.end()

            #expect(outbox.batches.map(\.isSealed) == [true], "the surface's end did not send the like")
            #expect(wallet.boostTotal(forTarget: key) == 1)
        }
    }

    /// After the outbox sent the like (10 s after the tap, or the surface's
    /// end), the tap takes the committed like back: its point is back, and
    /// the take-back is queued behind the stake for the server.
    @Test func aTapAfterTheLikeIsSentTakesTheCommittedLikeBack() {
        let (wallet, outbox) = Self.memberWallet()
        wallet.takesBackCommittedLikes = true
        let before = wallet.balance
        hosting { screen in
            let control = RecordingControl()
            screen.view.addSubview(control)
            let stakes = StakeSession(wallet: wallet, togglesLike: true)
            stakes.bind(control, to: post)
            stakes.stake(.likes(1), on: post, from: control)
            wallet.commitStakes(on: key)
            #expect(outbox.batches.map(\.isSealed) == [true])

            stakes.stake(.likes(1), on: post, from: control)

            #expect(wallet.boostTotal(forTarget: key) == 0)
            #expect(wallet.balance == before)
            #expect(outbox.batches.map(\.takesBack) == [false, true])
            #expect(control.calls.last == .show(total: 0, undoable: 0, animated: true))
        }
    }

    /// Where no take-back reaches the server, a committed like stays: the
    /// control shakes and nothing moves.
    @Test func aCommittedLikeStaysWhereNoTakeBackReachesTheServer() {
        let (wallet, outbox) = Self.memberWallet()
        hosting { screen in
            let control = RecordingControl()
            screen.view.addSubview(control)
            let stakes = StakeSession(wallet: wallet, togglesLike: true)
            stakes.bind(control, to: post)
            stakes.stake(.likes(1), on: post, from: control)
            wallet.commitStakes(on: key)
            let balance = wallet.balance
            control.calls.removeAll()

            let haptics = HapticRecorder.recording { stakes.stake(.likes(1), on: post, from: control) }

            #expect(haptics == [.error])
            #expect(control.calls == [.refusal])
            #expect(wallet.boostTotal(forTarget: key) == 1)
            #expect(wallet.balance == balance)
            #expect(outbox.batches.map(\.takesBack) == [false])
        }
    }

    /// Off the flag nothing changes: every tap stakes the amount asked, the
    /// likes pile up in one burst, and its Undo toast shows.
    @Test func offTheFlagEveryTapStakesAsBefore() {
        let (wallet, _) = Self.memberWallet()
        let before = wallet.balance
        hosting { screen in
            let control = RecordingControl()
            screen.view.addSubview(control)
            let stakes = StakeSession(wallet: wallet, togglesLike: false)
            stakes.bind(control, to: post)

            stakes.stake(.likes(1), on: post, from: control)
            stakes.stake(.likes(1), on: post, from: control)
            stakes.stake(.likes(2), on: post, from: control)

            #expect(wallet.boostTotal(forTarget: key) == 4)
            #expect(wallet.balance == before - 4)
            #expect(stakes.menuState(for: post).undoable == 4)
            #expect(Self.toasts(on: screen).count == 1)
        }
    }

    /// A guest who taps ♥, then signs in to an account that already likes the
    /// post, keeps that like: the tap run again takes nothing back.
    @Test func aGuestsLikeKeepsTheOneTheirAccountHolds() async {
        let (wallet, _) = Self.memberWallet()
        _ = wallet.stake(.likes(1), on: key)
        let gate = MemberGate(isMember: false)
        let signUp = SignsInAtOnce()
        gate.presenter = signUp
        let holder = GatedScreen(gate: gate)
        let control = RecordingControl()
        holder.view.addSubview(control)
        let stakes = StakeSession(wallet: wallet, togglesLike: true)
        stakes.bind(control, to: post)

        stakes.stake(.likes(1), on: post, from: control)
        while !signUp.asked { await Task.yield() }
        for _ in 0..<10 { await Task.yield() }

        #expect(wallet.boostTotal(forTarget: key) == 1)
    }

    private final class SignsInAtOnce: SignUpPresenting {
        private(set) var asked = false
        func presentSignUp(for action: GatedAction?, completion: @escaping @MainActor (Bool) -> Void) {
            asked = true
            completion(true)
        }
    }

    private final class GatedScreen: UIViewController, MemberGateProviding {
        let memberGate: any MemberGating
        init(gate: any MemberGating) {
            memberGate = gate
            super.init(nibName: nil, bundle: nil)
        }
        required init?(coder: NSCoder) { fatalError() }
    }
}
