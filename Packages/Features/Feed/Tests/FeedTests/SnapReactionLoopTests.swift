import AuthInterface
import CoreModels
import CoreNavigation
import CoreStorage
import DesignSystem
import EmoteKit
import EntityStore
import Foundation
import MediaCore
import MediaCoreFixtures
import PostGrid
import Testing
import UIKit
@testable import Feed
@testable import PostSurfaces

/// Up to three reactions per post on the reader's pages (#3216): a tap gives or
/// takes back, a long press repeats, the rail stays open, the ♥ of the page shows the draft live, whatever closes the
/// rail sends it once, and the button's four looks stand clear of their
/// neighbours.
@MainActor
@Suite(.serialized)
struct SnapReactionLoopTests {
    private static let heart = ViewerReactions.heartID
    private static let laugh = "noto:1f606"
    private static let fire = "noto:1f525"
    private static let clap = "noto:1f44f"
    private let post = PostID("p1")

    fileprivate static func defaults() -> UserDefaults {
        let name = "snap-reaction-loop-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    /// The app's likes and reactions, as the composition root builds them.
    @MainActor private final class App {
        let likes: ClassicLikeStore
        let reactions: PostReactions
        let stakes: StakeSession
        let recents = EmoteRecents(defaults: SnapReactionLoopTests.defaults())

        init() {
            let defaults = SnapReactionLoopTests.defaults()
            let scope = StorageScope(owner: .member(account: "acct-1", profile: "prof-1"))
            likes = ClassicLikeStore(
                wallet: WalletStore(defaults: defaults, scope: scope),
                outbox: LikeOutbox(defaults: defaults, key: ClassicLikeStore.outboxKey, scope: scope),
                reachesServer: true, scope: scope, defaults: defaults
            )
            let source = SimulatedPostReactions(
                catalog: .shared, recents: recents,
                baseCount: { emote, _ in emote.id == SnapReactionLoopTests.laugh ? 10 : 0 }
            )
            reactions = PostReactions(source: source, likes: likes, scope: scope)
            stakes = StakeSession(wallet: likes, reactions: reactions)
        }

        func rail(on host: Screen) -> SnapReactionRail {
            let source = SimulatedPostReactions(catalog: .shared, recents: recents)
            let rail = SnapReactionRail(host: host, source: source, engine: .shared, recents: recents, stakes: stakes)
            rail.reducesMotion = { true }
            return rail
        }
    }

    /// A guest's gate: it remembers what was asked, and answers.
    private final class GuestGate: MemberGating {
        let isMember = false
        var asked: [GatedAction] = []
        let answer: Bool
        init(answer: Bool) { self.answer = answer }
        func requireMember(for action: GatedAction) async -> Bool {
            asked.append(action)
            return answer
        }
    }

    private final class Screen: UIViewController, SnapReactionRailHost, MemberGateProviding {
        var memberGate: any MemberGating = MemberGate(isMember: true)
        var likes = 14
        let pressed = UIButton(frame: CGRect(x: 300, y: 700, width: 44, height: 44))
        lazy var pagerScrollLock = SnapPagerScrollLock { nil }
        func react(_ text: String, to id: PostID) { Issue.record("an emote was posted as a comment") }
        func likeState(for id: PostID) -> SnapReactionRail.LikeState { .init(count: likes, liked: false) }

        override func viewDidLoad() {
            super.viewDidLoad()
            view.addSubview(pressed)
        }
    }

    private func hosting(_ body: @MainActor (Screen) async throws -> Void) async rethrows {
        ReactionRailOverlay.debugStandsInTheWindow = true
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 440, height: 956))
        let screen = Screen()
        window.rootViewController = screen
        window.isHidden = false
        window.layoutIfNeeded()
        defer {
            window.rootViewController = nil
            window.subviews.forEach { $0.removeFromSuperview() }
            window.isHidden = true
        }
        try await body(screen)
    }

    private func open(_ rail: SnapReactionRail, on screen: Screen) throws -> ReactionRailOverlay {
        rail.open(for: post, from: ReactionRailOverlay.Source(
            view: screen.pressed, finger: nil
        )) { Issue.record("the ♥'s own tap ran") }
        return try #require(rail.debugOverlay)
    }

    // MARK: - The rail

    /// ❤️ leads, then the counted; a tap on, a tap off, a long press to ×2, the
    /// rail open, the page's ♥ and its number moving with it; the close sends it.
    @Test func theRailGivesAndItsCloseSends() async throws {
        try await hosting { screen in
            let app = App()
            let rail = app.rail(on: screen)
            let group = SnapAuthorLineActions(), control = Page(group)
            app.stakes.bind(control, to: post)
            let overlay = try open(rail, on: screen)
            #expect(overlay.rail.items.first?.isLike == true && overlay.rail.items.first?.count == 14)
            #expect(overlay.rail.items.dropFirst().first?.emote.id == Self.laugh)
            @MainActor func hold(_ index: Int) {
                let emote = overlay.rail.convert(overlay.rail.debugEmoteFrame(index), to: overlay.debugHost)
                #expect(overlay.debugHold(at: CGPoint(x: emote.midX, y: emote.midY)))
            }
            overlay.debugSettle()
            for (times, give) in [(1, false), (0, false), (2, true), (3, true), (0, false), (2, true)] {
                if give { hold(1) } else { overlay.rail.debugTap(1) }
                #expect(overlay.isPresented && overlay.rail.items[1].times == times)
                #expect(overlay.rail.items[1].count == 10 + times)
                #expect(group.reactionsView?.reactions.count ?? 0 == times, "the page's ♥ did not follow")
            }
            overlay.rail.debugTap(0)
            #expect(overlay.rail.items[0].times == 1 && overlay.rail.items[0].count == 15)
            #expect(!app.likes.isLiked(post.rawValue), "sent before the close")
            #expect(app.stakes.displayedCount(on: post, likes: 14) == 27)

            overlay.debugTapOutside()
            overlay.debugSettle()
            #expect(!rail.isOpen && rail.postID == nil && app.likes.isLiked(post.rawValue))
            #expect(app.reactions.given(on: post) == ViewerReactions([Self.laugh, Self.laugh, Self.heart]))
        }
    }

    /// Pressed again before the bubble is home: the first one's reactions are sent, and
    /// the new one gives and sends as any.
    @Test func openedAgainOnItsWayHomeItStillGives() async throws {
        try await hosting { screen in
            let app = App(), rail = app.rail(on: screen)
            let first = try open(rail, on: screen)
            first.rail.debugTap(1)
            rail.close()
            let overlay = try open(rail, on: screen)
            #expect(app.reactions.given(on: post) == ViewerReactions([Self.laugh]), "the first one's were lost")
            #expect(rail.isOpen && rail.postID == post)
            overlay.rail.debugTap(0)
            #expect(overlay.rail.items[0].times == 1, "the new one gives nothing")
            rail.close(animated: false)
            #expect(rail.postID == nil && app.likes.isLiked(post.rawValue))
            #expect(!screen.pagerScrollLock.holders.contains(.reactionRail))
        }
    }

    /// Something presented over the page already: no rail, and nothing held.
    @Test func overAnotherPresentationNothingOpensNorIsHeld() async {
        await hosting { screen in
            let rail = App().rail(on: screen)
            screen.present(UIViewController(), animated: false)
            #expect(screen.presentedViewController != nil, "guard: something is up")
            rail.open(for: post, from: ReactionRailOverlay.Source(view: screen.pressed)) {}
            #expect(!rail.isOpen && rail.postID == nil)
            #expect(!screen.pagerScrollLock.holders.contains(.reactionRail), "the pages no longer swipe")
        }
    }

    /// The page's like count moving under an open rail (its own like, a
    /// stranger's) keeps ❤️'s badge and counts it once.
    @Test func aLikeCountedMeanwhileKeepsTheBadge() async throws {
        try await hosting { screen in
            let app = App()
            let rail = app.rail(on: screen)
            let overlay = try open(rail, on: screen)
            overlay.debugSettle()
            let heart = overlay.rail.convert(overlay.rail.debugEmoteFrame(0), to: overlay.debugHost)
            #expect(overlay.debugHold(at: CGPoint(x: heart.midX, y: heart.midY)))
            #expect(overlay.rail.items[0].count == 16)
            rail.likeChanged(on: post)
            #expect(overlay.rail.items[0].count == 16 && overlay.rail.items[0].times == 2)
            screen.likes = 20
            rail.likeChanged(on: post)
            #expect(overlay.rail.items[0].count == 22 && overlay.rail.items[0].times == 2)
            rail.close(animated: false)
        }
    }

    /// Opened again: what was given is on it, the fourth emote takes the oldest
    /// one's place, and closing on what stood before sends nothing.
    @Test func openedAgainItHoldsWhatWasGiven() async throws {
        try await hosting { screen in
            let app = App()
            app.stakes.draftReactions(ViewerReactions([Self.laugh, Self.fire, Self.clap]), on: post)
            app.stakes.sendReactions(on: post, from: screen)
            let rail = app.rail(on: screen)
            let overlay = try open(rail, on: screen)
            #expect(overlay.rail.items.filter(\.isMine).count == 3 && overlay.given.count == 3)
            overlay.rail.debugTap(0)
            #expect(app.reactions.given(on: post) == ViewerReactions([Self.fire, Self.clap, Self.heart]))
            overlay.rail.debugTap(0)
            #expect(app.reactions.given(on: post) == ViewerReactions([Self.fire, Self.clap]), "a second tap: taken back")
            rail.close(animated: false)
            #expect(!rail.isOpen && app.reactions.given(on: post) == ViewerReactions([Self.fire, Self.clap]))
        }
    }

    /// The library, the rail's close, the screen gone: each sends the draft.
    @Test func everyCloseSends() async throws {
        try await hosting { screen in
            let ways: [(ReactionRailOverlay, SnapReactionRail) -> Void] = [
                { overlay, _ in overlay.debugTapOutside() },
                { _, rail in rail.close() },
                { _, rail in rail.close(animated: false) },
                { overlay, _ in
                    overlay.expand()
                    overlay.debugSettle()
                    overlay.debugTapOutside()
                }
            ]
            for way in ways {
                let app = App(), rail = app.rail(on: screen)
                let overlay = try open(rail, on: screen)
                overlay.rail.debugTap(0)
                way(overlay, rail)
                overlay.debugSettle()
                #expect(!rail.isOpen && app.likes.isLiked(post.rawValue))
                #expect(app.reactions.given(on: post) == .heart)
            }
        }
    }

    /// A guest's first tap closes the rail on the gate, moving nothing; the
    /// reaction is given once they signed up, and never if they did not.
    @Test(arguments: [true, false]) func aGuestMeetsTheGateOnTheFirstTap(_ joins: Bool) async throws {
        try await hosting { screen in
            let gate = GuestGate(answer: joins)
            screen.memberGate = gate
            let app = App(), rail = app.rail(on: screen)
            let overlay = try open(rail, on: screen)
            overlay.rail.debugTap(1)
            #expect(!rail.isOpen && app.reactions.given(on: post).isEmpty, "a guest reacted")
            var looks = 0
            while looks < 2_000, gate.asked.isEmpty || (joins && app.reactions.given(on: post).isEmpty) {
                looks += 1
                await Task.yield()
            }
            #expect(gate.asked == [.like])
            #expect(app.reactions.given(on: post) == (joins ? ViewerReactions([Self.laugh]) : ViewerReactions.none))
        }
    }

    // MARK: - The ♥ of the media page

    /// The page's cell, as the session sees it.
    private final class Page: UIView, StakeControl {
        let group: SnapAuthorLineActions
        init(_ group: SnapAuthorLineActions) {
            self.group = group
            super.init(frame: .zero)
        }
        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
        func showReactions(_ given: ViewerReactions, besideLikes: Int64, animated: Bool) {
            group.setReactions(given, animated: animated)
        }
        func showStake(total: Int, state: StakeMenu.State, animated: Bool) { group.setLiked(total > 0) }
        func playStakeSpend(_ amount: Int) {}
        func playStakeRefund(_ amount: Int) {}
        func playStakeRefusal() {}
    }

    /// The four looks at every width: on the ♥'s centre line, off the star and
    /// off the digits; the slots do not move.
    @Test(arguments: [320, 375, 440] as [CGFloat])
    func theFourLooksStandClear(_ width: CGFloat) throws {
        let group = SnapAuthorLineActions()
        group.frame = CGRect(x: 0, y: 0, width: max(SnapAuthorLineActions.leastWidth, width / 2 - 60), height: 44)
        for action in SnapAuthorLineActions.Action.allCases { group.setCount(74_000, for: action) }
        group.layoutIfNeeded()
        let heart = try #require(group.debugButton(.like)), star = try #require(group.debugButton(.save))
        let places = [heart.center, star.center]
        for given in [[Self.fire], [Self.fire, Self.laugh], [Self.fire, Self.laugh, Self.heart]] {
            group.setReactions(ViewerReactions(given), animated: false)
            group.layoutIfNeeded()
            let view = try #require(group.reactionsView)
            let frame = view.convert(view.bounds, to: group)
            #expect(view.debugTiles.count == given.count && heart.configuration?.image == nil)
            #expect(abs(frame.midX - heart.center.x) < 0.01 && abs(frame.midY - heart.center.y) <= 2)
            #expect(given.count > 1 || abs(frame.width - 26) < 0.01)
            let starInk = star.center.x - SnapAuthorLineActions.iconInkWidth / 2
            #expect(frame.maxX <= starInk - SnapAuthorLineActions.reactionsClearance + 0.01, "on the star")
            let digits = heart.center.y + SnapAuthorLineActions.iconSide / 2 + SnapAuthorLineActions.countGap
                + SnapAuthorLineActions.countFont.ascender - SnapAuthorLineActions.countFont.capHeight
            #expect(frame.maxY <= digits, "on the count: \(frame.maxY) over \(digits)")
            #expect([heart.center, star.center] == places)
        }
        group.setReactions(.heart, animated: false)
        #expect(group.reactionsView == nil && heart.configuration?.image != nil)
        group.setReactions(ViewerReactions.none, animated: false)
        #expect(group.reactionsView == nil && heart.configuration?.image != nil)
    }

    /// VoiceOver: "React", the total in words, what was given.
    @Test func theHeartSaysWhatWasGiven() throws {
        let group = SnapAuthorLineActions()
        group.setReactions(ViewerReactions([Self.heart, Self.laugh, Self.laugh]), animated: false)
        group.setCount(74_000, for: .like)
        let element = try #require(group.actionElements.first)
        #expect(element.accessibilityLabel == "React")
        #expect(element.accessibilityValue == "74 thousand reactions, You reacted with ❤️ and 😆 twice")
        #expect(element.accessibilityTraits.contains(.selected))
        #expect(element.accessibilityCustomActions == nil)
    }
}
