import CoreModels
import CoreNavigation
import CoreStorage
import DesignSystem
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import Chat
@testable import ThreadKit

/// What a horizontal drag does on a conversation (#2843,
/// `dev/engineering/GESTURES.md` §11): a leftward one pushes the
/// correspondent's profile, from the edge as from the interior, but where the
/// content keeps it; a rightward one goes back from anywhere.
@MainActor
struct ConversationThreadSwipesTests {
    /// A conversation with `peer`, whose profile can be made.
    private final class Driver: ConversationThreadDriving {
        var onPhaseChange: ((ConversationThreadPhase) -> Void)?
        var onPeerChange: ((ConversationThreadPerson) -> Void)?
        var onViewerChange: ((ConversationThreadPerson) -> Void)?
        var onReplyStateChange: ((ConversationThreadReplyDraft?) -> Void)?
        var onActionNotice: ((String, String) -> Void)?
        var onPinnedChange: ((Bool?) -> Void)?
        var onLoadingOlderChange: ((Bool) -> Void)?

        private(set) var peer: ProfileID?
        private(set) var profilesMade = 0

        init(peer: ProfileID?) { self.peer = peer }

        func viewDidLoad() {
            onPeerChange?(ConversationThreadPerson(id: peer, name: "Ava", avatarURL: nil))
            onPhaseChange?(.content([]))
        }
        func resolve(_ id: ProfileID) {
            peer = id
            onPeerChange?(ConversationThreadPerson(id: id, name: "Ava", avatarURL: nil))
        }
        func refresh() {}
        func send(_ text: String) {}
        func beginReply(to messageID: String) {}
        func cancelReply() {}
        func forward(_ messageID: String) {}
        func delete(_ messageID: String) {}
        func didTapIdentity() {}
        func togglePinned() {}
        func peerProfileDestination() -> UIViewController? {
            guard peer != nil else { return nil }
            profilesMade += 1
            return UIViewController()
        }
    }

    private func makeScreen(
        peer: ProfileID? = ProfileID("them"), mode: ConversationThreadMode = .full
    ) -> (ConversationThreadViewController, Driver, UIWindow) {
        let driver = Driver(peer: peer)
        let screen = ConversationThreadViewController(
            driver: driver, mode: mode, prefill: "", imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            presence: SectionPresenceStore(scope: StorageScope()),
            voicePlayed: VoicePlayedStore(scope: StorageScope())
        )
        let stack = UINavigationController(rootViewController: UIViewController())
        stack.pushViewController(screen, animated: false)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = stack
        window.isHidden = false
        window.layoutIfNeeded()
        return (screen, driver, window)
    }

    private static let left = CGVector(dx: -800, dy: 0)

    /// Whether a drag from `point` pushes a screen, by the arbiter's own gate.
    private func pushes(_ screen: ConversationThreadViewController, from point: CGPoint, _ way: CGVector = left) -> Bool {
        let velocity = CGPoint(x: way.dx, y: way.dy)
        guard case .push(let make)? = screen.swipeArbiter?.debugStage(origin: point, velocity: velocity) else { return false }
        return make() != nil
    }

    @Test func aLeftwardDragPushesThePeersProfile() {
        let (screen, _, window) = makeScreen()
        defer { window.isHidden = true }
        for x in [40, 200, 385] as [CGFloat] {
            #expect(pushes(screen, from: CGPoint(x: x, y: 300)), "from \(x)")
        }
        #expect(!pushes(screen, from: CGPoint(x: 200, y: 300), CGVector(dx: 800, dy: 0)), "rightward is back's")
        #expect(!pushes(screen, from: CGPoint(x: 200, y: 300), CGVector(dx: -300, dy: -800)), "vertical scrolls")
    }

    /// The table says it, with the pill as the way there without the gesture.
    @Test func theTableDeclaresThePush() {
        let (screen, driver, window) = makeScreen(peer: nil)
        defer { window.isHidden = true }
        #expect(screen.swipeTable(at: .zero) == SwipeTable())
        driver.resolve(ProfileID("them"))
        let table = screen.swipeTable(at: .zero)
        #expect(table == SwipeTable([.leftward: .action(SwipeAction(.push, equivalent: .control("Ava")))]))
        #expect(table.violations(at: .pushed).isEmpty)
    }

    @Test func withNoPeerThereIsNothingToPush() {
        let (screen, driver, window) = makeScreen(peer: nil)
        defer { window.isHidden = true }
        #expect(!pushes(screen, from: CGPoint(x: 200, y: 300)), "a group, or a peer still resolving")
        driver.resolve(ProfileID("them"))
        #expect(pushes(screen, from: CGPoint(x: 200, y: 300)), "resolved since: the table is read at each drag")
    }

    @Test func aPreviewHasNoSwipe() {
        let (screen, _, window) = makeScreen(mode: .preview)
        defer { window.isHidden = true }
        #expect(screen.swipeArbiter == nil)
    }

    /// The composer, and a strip that scrolls sideways, even one at its end.
    @Test func theContentKeepsALeftwardDrag() {
        let (screen, _, window) = makeScreen()
        defer { window.isHidden = true }
        let composer = screen.debugComposeBar
        let inComposer = composer.convert(CGPoint(x: composer.bounds.midX, y: composer.bounds.midY), to: screen.view)
        #expect(!pushes(screen, from: inComposer), "the composer's")
        let strip = UIScrollView(frame: CGRect(x: 0, y: 280, width: 390, height: 60))
        strip.contentSize = CGSize(width: 900, height: 60)
        screen.view.addSubview(strip)
        #expect(!pushes(screen, from: CGPoint(x: 200, y: 300)), "a strip's")
        strip.contentOffset.x = 510
        #expect(!pushes(screen, from: CGPoint(x: 200, y: 300)), "at its end, its own band")
        strip.contentSize.width = 390
        #expect(pushes(screen, from: CGPoint(x: 200, y: 300)), "nothing to scroll")
    }

    /// Back is held by none of it: from anywhere, over a strip and over the
    /// composer.
    @Test func aRightwardDragGoesBackFromAnywhere() {
        let (screen, _, window) = makeScreen()
        defer { window.isHidden = true }
        let strip = UIScrollView(frame: CGRect(x: 0, y: 280, width: 390, height: 60))
        strip.contentSize = CGSize(width: 900, height: 60)
        screen.view.addSubview(strip)
        let composer = screen.debugComposeBar
        let inComposer = composer.convert(CGPoint(x: composer.bounds.midX, y: composer.bounds.midY), to: screen.view)
        let context = SwipeContext(place: .pushed, back: .available(.native))
        for point in [CGPoint(x: 4, y: 200), CGPoint(x: 200, y: 200), CGPoint(x: 200, y: 300), inComposer] {
            #expect(NativePopGate.contentPopBegins(on: screen, at: point, context: context), "from \(point)")
        }
    }
}
