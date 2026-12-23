import CoreModels
import CoreStorage
import DesignSystem
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import Chat
@testable import ThreadKit
@testable import PostSurfaces

/// The conversation drawn as a text post's screen, driven
/// by a fake: what it lists, how it groups, what the composer and the footer
/// are wired to, and what a peek leaves out.
@MainActor
struct ConversationThreadViewControllerTests {
    private final class FakeDriver: ConversationThreadDriving {
        var onPhaseChange: ((ConversationThreadPhase) -> Void)?
        var onPeerChange: ((ConversationThreadPerson) -> Void)?
        var onViewerChange: ((ConversationThreadPerson) -> Void)?
        var onReplyStateChange: ((ConversationThreadReplyDraft?) -> Void)?
        var onActionNotice: ((String, String) -> Void)?
        var onPinnedChange: ((Bool?) -> Void)?
        var onLoadingOlderChange: ((Bool) -> Void)?

        var initial: ConversationThreadPhase
        private(set) var sent: [String] = []
        private(set) var didLoad = false
        private(set) var replies: [String] = []
        /// What the inbox would say about the pin; nil is a draft.
        var pinned: Bool? = false
        /// Where the thread remembers its shape; nil keeps none.
        var presenceKey: String?

        init(initial: ConversationThreadPhase) { self.initial = initial }

        func viewDidLoad() {
            didLoad = true
            onPeerChange?(ConversationThreadPerson(id: ProfileID("them"), name: "Ava", avatarURL: nil))
            onPinnedChange?(pinned)
            onPhaseChange?(initial)
        }
        private(set) var refreshes = 0
        func refresh() { refreshes += 1 }
        func send(_ text: String) { sent.append(text) }
        func beginReply(to messageID: String) { replies.append(messageID) }
        func cancelReply() {}
        func forward(_ messageID: String) {}
        func delete(_ messageID: String) {}
        func didTapIdentity() {}
        func togglePinned() {
            guard let pinned else { return }
            self.pinned = !pinned
            onPinnedChange?(self.pinned)
        }
    }

    /// Kept as the fixture's fourth member so every destructuring stays put;
    /// the thread has no footer accessory since #680.
    private final class FakeAccessory {}

    /// `minutes` past the START of today — anchored to the calendar day, not
    /// to now, so the fixture's days are the same at 00:10 and at 23:50 (an
    /// "half an hour ago" message falls on yesterday just after midnight).
    private static func message(_ id: String, daysBack: Int, minutes: Double, mine: Bool) -> ConversationThreadMessage {
        let calendar = Calendar.current
        let day = calendar.date(byAdding: .day, value: -daysBack, to: calendar.startOfDay(for: Date()))!
        return ConversationThreadMessage(
            id: id, senderID: ProfileID(mine ? "me" : "them"), body: "Message \(id)",
            sentAt: day.addingTimeInterval(minutes * 60), isMine: mine, quote: nil
        )
    }

    /// A voice message of the viewer's shows its send beside "You", as a
    /// text does — its bubble keeps its play button (the owner,
    /// 2026-11-07); its failure is its bubble's own. A photo shows it on its
    /// picture.
    @Test func aVoiceMessageSendsBesideTheName() {
        func message(_ media: ConversationThreadMedia?, _ delivery: ConversationThreadDelivery, mine: Bool = true)
            -> ConversationThreadMessage {
            ConversationThreadMessage(
                id: "v", senderID: ProfileID("me"), body: "", sentAt: Date(), isMine: mine, quote: nil,
                media: media, delivery: delivery
            )
        }
        let voice = ConversationThreadMedia(kind: .voice, url: nil, duration: 4)
        let photo = ConversationThreadMedia(kind: .image, url: nil)
        typealias Screen = ConversationThreadViewController
        #expect(Screen.deliveryBesideName(of: message(voice, .sending)) == .sending)
        #expect(Screen.deliveryBesideName(of: message(voice, .failed)) == nil)
        #expect(Screen.deliveryBesideName(of: message(nil, .failed)) == .failed)
        #expect(Screen.deliveryBesideName(of: message(photo, .sending)) == nil)
        #expect(Screen.deliveryBesideName(of: message(voice, .sending, mine: false)) == nil)
        // The delivered copy of a voice take is the same send: its spinner
        // hands over to the time.
        #expect(Screen.isSameSend(message(voice, .sending), message(ConversationThreadMedia(kind: .voice, url: nil, duration: 4.2), .sent)))
        #expect(!Screen.isSameSend(message(voice, .sending), message(nil, .sent)))
        #expect(!Screen.isSameSend(message(voice, .sending), message(ConversationThreadMedia(kind: .voice, url: nil, duration: 9), .sent)))
    }

    /// Oldest first: two in the evening two days ago, two early today.
    private static let transcript = [
        message("m1", daysBack: 2, minutes: 20 * 60, mine: false),
        message("m2", daysBack: 2, minutes: 20 * 60 + 30, mine: true),
        message("m3", daysBack: 0, minutes: 1, mine: false),
        message("m4", daysBack: 0, minutes: 2, mine: true),
    ]

    private func makeScreen(
        mode: ConversationThreadMode = .full,
        prefill: String = "",
        phase: ConversationThreadPhase = .content(transcript),
        now: Date? = nil,
        dayClock: MinuteClock? = nil,
        skeletonClock: LoadingClock? = nil,
        presence: SectionPresenceStore? = nil,
        presenceKey: String? = nil,
        anchorsShortStream: Bool = false
    ) -> (ConversationThreadViewController, FakeDriver, FakeAccessory, UIWindow) {
        let driver = FakeDriver(initial: phase)
        driver.presenceKey = presenceKey
        let accessory = FakeAccessory()
        let screen = ConversationThreadViewController(
            driver: driver, mode: mode, prefill: prefill,
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            presence: presence ?? SectionPresenceStore(scope: StorageScope()),
            voicePlayed: VoicePlayedStore(scope: StorageScope())
        )
        // One "now" for the seed and the titles: a run crossing midnight
        // read the clock on either side of it.
        if let now { screen.dayClock = MinuteClock(now: { now }) }
        if let dayClock { screen.dayClock = dayClock }
        if let skeletonClock { screen.skeletonClock = skeletonClock }
        screen.anchorsShortStream = anchorsShortStream
        let navigation = UINavigationController(rootViewController: screen)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = navigation
        window.isHidden = false
        // ⚠️ NOT THE SYSTEM KEYBOARD. Its guide is app-wide: a suite running
        // alongside that focuses a field (on CI, with no hardware keyboard)
        // lifted this field by the keyboard's height, and the slack, the
        // clearance and the toolbar gap with it — the same numbers on every
        // starved run (#2392). The composer rests on a keyboard parked below
        // the screen; the keyboard tests move one of their own
        // (`ComposerProbes.fakeKeyboard`).
        // A screen with no composer on show (a reader's channel, say) has
        // nothing to park.
        if screen.debugComposeBar.isDescendant(of: screen.view) {
            _ = ComposerProbes.fakeKeyboard(
                in: screen.view, for: screen.debugComposeBar,
                top: max(screen.view.bounds.height, window.bounds.height) + 100
            )
        }
        screen.view.layoutIfNeeded()
        return (screen, driver, accessory, window)
    }

    /// The day pills are the `day` role (#3028): today's is "Today", two days
    /// back its weekday — and they stay alive: past midnight, without a
    /// reload, "Today" turns into "Yesterday".
    @Test func theDayPillsNameTheirDaysAndTurnAtMidnight() throws {
        let morning = Calendar.current.startOfDay(for: Date()).addingTimeInterval(3 * 3_600)
        var now = morning
        let clock = MinuteClock(now: { now })
        let (screen, _, _, window) = makeScreen(dayClock: clock)
        defer { window.isHidden = true }
        window.layoutIfNeeded() // the pills in the window: a tick skips what is off screen
        let stream = try #require(Self.firstView(UICollectionView.self, in: screen.view))
        stream.layoutIfNeeded()
        func titles() -> [String] {
            stream.indexPathsForVisibleSupplementaryElements(ofKind: DayPillHeaderView.elementKind)
                .sorted { $0.section < $1.section }
                .compactMap { (stream.supplementaryView(forElementKind: DayPillHeaderView.elementKind, at: $0) as? DayPillHeaderView)?.title }
        }
        let twoDaysBack = Self.transcript[0].sentAt
        #expect(titles() == [TimeText.string(twoDaysBack, as: .day, now: morning), "Today"])
        #expect(titles().first != "Yesterday" && titles().first?.contains(where: \.isNumber) == false, "a weekday within the week")
        now = morning.addingTimeInterval(86_400)
        clock.tick()
        #expect(titles().last == "Yesterday", "\(titles())")
    }

    /// ⚠️ LOOKS, NOT A WALL-CLOCK DEADLINE: a starved main thread can spend
    /// a deadline's seconds with no look at all (the runs #2092 failed took
    /// 240–255 s). 6,000 looks is about a minute on a free main actor.
    private static func settle(looks: Int = 6_000, _ condition: () -> Bool) async -> Bool {
        for _ in 0..<looks {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }

    private static func firstView<T: UIView>(_ type: T.Type, in view: UIView) -> T? {
        if let match = view as? T { return match }
        for subview in view.subviews {
            if let match = firstView(type, in: subview) { return match }
        }
        return nil
    }

    /// ⚠️ A FAILED FIRST LOAD HAS A WAY OUT (#797). It said "Pull to retry"
    /// on a screen with no pull; it now offers Try Again, which reloads.
    @Test func aFailedFirstLoadOffersTryAgain() throws {
        let (screen, driver, _, window) = makeScreen(phase: .failed("Couldn't load this conversation"))
        defer { window.isHidden = true }
        let status = try #require(Self.firstView(EmptyStateView.self, in: screen.view))
        #expect(!status.isHidden, "the failure was not shown")
        let button = try #require(Self.firstView(UIButton.self, in: status))
        #expect(!button.isHidden)
        #expect(button.configuration?.title == "Try Again")

        button.sendActions(for: .primaryActionTriggered)

        #expect(driver.refreshes == 1)
    }

    /// The first load's skeleton on the kit's timing (#1770): nothing for
    /// the delay, the bones after it, and after 10 s "Taking longer than
    /// usual" with Try Again, which loads again.
    @Test func theFirstLoadsBonesFollowTheGate() throws {
        let time = ManualLoadingClock()
        let (screen, driver, _, window) = makeScreen(phase: .loading, skeletonClock: time.clock)
        defer { window.isHidden = true }
        #expect(screen.debugSkeletonRowCount == 0, "bones before the delay")
        time.advance(LoadingTiming.skeletonDelay)
        #expect(screen.debugSkeletonRowCount > 0)

        time.advance(LoadingTiming.takingLonger)
        #expect(screen.debugSkeletonRowCount == 0)
        let status = try #require(Self.firstView(EmptyStateView.self, in: screen.view))
        #expect(!status.isHidden)
        #expect(status.debugTitle == TakingLongerCopy.title)
        status.debugTapAction()
        #expect(driver.refreshes == 1)
        #expect(status.isHidden, "Try Again keeps the status up")
    }

    /// The cold skeleton is the thread's last-known shape (#1774): as many
    /// message rows as it had (up to the fold), the day chip's bone over
    /// them, a picture's bone where it had pictures — and nothing at all for
    /// a thread that was empty.
    @Test func theSkeletonIsTheThreadsLastKnownShape() throws {
        let presence = SectionPresenceStore(defaults: try #require(UserDefaults(suiteName: "thread-\(UUID().uuidString)")),
        scope: StorageScope())
        presence.remember(2, screen: "thread.c1", section: "messages")
        presence.remember(1, screen: "thread.c1", section: "media")
        let time = ManualLoadingClock()
        let (screen, _, _, window) = makeScreen(
            phase: .loading, skeletonClock: time.clock, presence: presence, presenceKey: "thread.c1"
        )
        defer { window.isHidden = true }
        time.advance(LoadingTiming.skeletonDelay)
        #expect(screen.debugSkeletonRowCount == 2)
        #expect(screen.debugShowsSkeletonDay)

        presence.remember(0, screen: "thread.c2", section: "messages")
        let (empty, _, _, emptyWindow) = makeScreen(
            phase: .loading, skeletonClock: time.clock, presence: presence, presenceKey: "thread.c2"
        )
        defer { emptyWindow.isHidden = true }
        time.advance(LoadingTiming.skeletonDelay)
        #expect(empty.debugSkeletonRowCount == 0, "bones for a thread that was empty")
    }

    @Test func messagesAreGroupedByDayOldestFirst() throws {
        let (screen, driver, _, _) = makeScreen()
        #expect(driver.didLoad)
        let stream = try #require(Self.firstView(UICollectionView.self, in: screen.view))
        #expect(stream.numberOfSections == 2)
        #expect(stream.numberOfItems(inSection: 0) == 2)
        #expect(stream.numberOfItems(inSection: 1) == 2)
        #expect(stream.cellForItem(at: IndexPath(item: 0, section: 0)) is ThreadRowCell)
    }

    /// Older history on its way shows at the top of the thread, and only
    /// while it is on its way (#600); a peek, which pages nothing, never shows it.
    @Test func olderHistoryOnItsWayShowsAtTheTop() {
        let (screen, driver, _, window) = makeScreen()
        #expect(!screen.isShowingOlderSpinner)

        driver.onLoadingOlderChange?(true)
        #expect(screen.isShowingOlderSpinner)
        driver.onLoadingOlderChange?(false)
        #expect(!screen.isShowingOlderSpinner)

        let (peek, peekDriver, _, peekWindow) = makeScreen(mode: .preview)
        peekDriver.onLoadingOlderChange?(true)
        #expect(!peek.isShowingOlderSpinner)
        _ = (window, peekWindow)
    }

    /// ⚠️ NO BLUR UNDER THE HEADER (#750, the owner's call 2026-10-09, back
    /// from #741): as on every other screen, only the window's status-bar
    /// blur is up there — the stream clears its own top edge.
    @Test func theHeaderHasNoBlurOfItsOwn() throws {
        let (screen, _, _, _) = makeScreen()
        let stream = try #require(Self.firstView(UICollectionView.self, in: screen.view))
        #expect(stream.topEdgeEffect.isHidden, "a blur under the header")
    }

    /// ⚠️ NO FROST BAND, TOP OR BOTTOM. The thread drew its own 132pt frost
    /// under the window's status-bar blur — a blur over a blur (asked
    /// 2026-10-02) — and a frost with a white veil behind the composer, which
    /// washed the media under it grey-white (#2743, the owner 2026-12-05).
    /// Neither is left, in a full thread or a peek.
    @Test func theThreadHasNoFrostBand() throws {
        for mode in [ConversationThreadMode.full, .preview] {
            let (screen, _, _, _) = makeScreen(mode: mode)
            screen.view.layoutIfNeeded()
            // The bands, not the day pills' chips (blur too, by design).
            let bands = Self.descendants(of: screen.view).filter { $0 is ProgressiveFrostView }
            #expect(bands.isEmpty, "\(mode): \(bands.map { $0.convert($0.bounds, to: screen.view) })")
        }
    }

    /// #2743: the composer's bottom edge is UIKit's soft scroll edge, the
    /// inbox's material: the stream's bottom edge effect is `.soft` and
    /// shown, and the composer stands over the stream's foot as its pocket
    /// (`SoftBottomEdge`), worn once the screen is on a window.
    @Test func theComposerStandsOnTheSoftEdge() throws {
        let (screen, _, _, window) = makeScreen()
        window.layoutIfNeeded() // the pills in the window: a tick skips what is off screen
        let stream = try #require(Self.firstView(UICollectionView.self, in: screen.view))
        let edge = screen.debugBottomEdge
        #expect(edge.isWorn, "the edge is not worn on the window")
        #expect(stream.bottomEdgeEffect.style == .soft)
        #expect(!stream.bottomEdgeEffect.isHidden)
        #expect(edge.pocket === screen.debugComposeBar, "the composer is not the edge's pocket")
        #expect(edge.scrollView === stream)
        #expect(screen.debugComposeBar.interactions.contains { $0 is UIScrollEdgeElementContainerInteraction })
        // A peek has no composer, and no edge of its own.
        let (peek, _, _, _) = makeScreen(mode: .preview)
        #expect(!peek.debugBottomEdge.isWorn)
    }

    /// The send arrow is the post's tint (`CommentsInputBar.sendTint`), not
    /// the conversation's inherited tint.
    @Test func theSendArrowIsThePostsBlue() throws {
        let (screen, _, _, _) = makeScreen()
        let bar = try #require(Self.firstView(CommentsInputBar.self, in: screen.view))
        bar.draftText = "On my way"
        #expect(bar.debugShowsFieldSend)
        let color = bar.debugFieldSend.configuration?.baseForegroundColor
        for style in [UIUserInterfaceStyle.light, .dark] {
            let traits = UITraitCollection(userInterfaceStyle: style)
            #expect(color?.resolvedColor(with: traits) == CommentsInputBar.sendTint.resolvedColor(with: traits))
        }
    }

    /// ⚠️ A LINE BREAK MOVES THE THREAD IN ONE ANIMATION. The field grows, the
    /// bar with it, the stream's clearance and offset (`syncBottomClearance`) all land in the same
    /// spring — and on the way back down. The pin never moves.
    @Test func aLineBreakMovesTheStreamInTheFieldsAnimation() throws {
        let long = (0..<60).map { index in
            Self.message("m\(index)", daysBack: 0, minutes: Double(index), mine: index.isMultiple(of: 3))
        }
        let (screen, _, _, window) = makeScreen(phase: .content(long))
        // ON SCREEN: off a window the field takes its height at once (there
        // is nothing to watch), and the navigation controller installs the
        // screen's view in the window on its own layout pass.
        window.layoutIfNeeded() // the pills in the window: a tick skips what is off screen
        let stream = try #require(Self.firstView(UICollectionView.self, in: screen.view))
        let bar = try #require(Self.firstView(CommentsInputBar.self, in: screen.view))
        try #require(bar.window === window, "guard: the composer is not on screen")
        let pin = bar.debugRailButton.convert(bar.debugRailButton.bounds, to: window)
        Self.removeAllAnimations(in: window)
        let inset = stream.contentInset.bottom

        bar.draftText = "One\nTwo\nThree\nFour"
        #expect(stream.contentInset.bottom > inset + 20, "guard: the grown bar moved the clearance")
        #expect(Self.isAnimated(bar.debugField), "the field jumped")
        #expect(Self.isAnimated(stream), "the stream jumped while the field grew")
        let pinNow = bar.debugRailButton.convert(bar.debugRailButton.bounds, to: window)
        #expect(abs(pinNow.minY - pin.minY) < 0.5, "the pin moved: \(pinNow) vs \(pin)")

        Self.removeAllAnimations(in: window)
        bar.draftText = ""
        #expect(abs(stream.contentInset.bottom - inset) < 0.5)
        #expect(Self.isAnimated(bar.debugField), "the field snapped back")
        #expect(Self.isAnimated(stream), "the stream snapped back")
    }

    private static func descendants(of view: UIView) -> [UIView] {
        view.subviews + view.subviews.flatMap { descendants(of: $0) }
    }

    private static func removeAllAnimations(in view: UIView) {
        view.layer.removeAllAnimations()
        for subview in view.subviews { removeAllAnimations(in: subview) }
    }

    private static func isAnimated(_ view: UIView) -> Bool {
        !(view.layer.animationKeys() ?? []).isEmpty
    }

    /// ⚠️ **ON THE TAIL IN THE SAME TURN, NOT ONE TURN LATER.** Estimated row
    /// heights refine as the tail realises, so a single pass lands short; the
    /// correction used to be a second pass a run-loop turn later — after the
    /// short frame had been committed, and with nothing left to retry when that
    /// pass refined the heights again. Read synchronously, with no hop allowed.
    @Test func aLongTranscriptOpensExactlyOnItsNewestMessage() throws {
        let long = (0..<80).map { index in
            Self.message("m\(index)", daysBack: 0, minutes: Double(index),
                         mine: index.isMultiple(of: 3))
        }
        let (screen, _, _, _) = makeScreen(phase: .content(long))
        let stream = try #require(Self.firstView(UICollectionView.self, in: screen.view))

        let tail = stream.contentSize.height + stream.adjustedContentInset.bottom - stream.bounds.height
        #expect(stream.contentSize.height > stream.bounds.height * 2, "guard: the transcript scrolls")
        #expect(abs(stream.contentOffset.y - tail) < 1,
                "opened \(Int(tail - stream.contentOffset.y))pt short of the newest message")
        let newest = IndexPath(item: long.count - 1, section: 0)
        #expect(stream.indexPathsForVisibleItems.contains(newest), "the newest message is not on screen")
    }

    // MARK: - #1799: a short transcript starts from the bottom

    /// Where the stream's content ends on screen, and where the composer's
    /// clearance begins: the two meet when the transcript rests at its tail.
    private static func contentBottomAndClearance(_ stream: UICollectionView) -> (content: CGFloat, clearance: CGFloat) {
        (stream.contentSize.height - stream.contentOffset.y,
         stream.bounds.height - stream.adjustedContentInset.bottom)
    }

    /// The experiment on: four messages rest just above the composer, the
    /// room above them worn in the top inset.
    @Test func aShortTranscriptRestsAboveTheComposer() throws {
        let (screen, _, _, window) = makeScreen(anchorsShortStream: true)
        window.layoutIfNeeded() // the pills in the window: a tick skips what is off screen
        let stream = try #require(Self.firstView(UICollectionView.self, in: screen.view))

        #expect(screen.bottomAnchorSlack > 100, "a four-message transcript wears no slack: \(screen.bottomAnchorSlack)")
        let edges = Self.contentBottomAndClearance(stream)
        #expect(abs(edges.content - edges.clearance) < 1, "the transcript ends at \(edges.content), the composer at \(edges.clearance)")
        #expect(abs(stream.contentInset.top - (SnapCommentsLayout.streamTopBreath + screen.bottomAnchorSlack)) < 0.5)
        #expect(abs(stream.contentOffset.y + stream.adjustedContentInset.top) < 1, "a short transcript scrolled")
    }

    /// The experiment off: the same transcript is top-aligned, as before.
    @Test func withoutTheExperimentAShortTranscriptHangsFromTheTop() throws {
        let (screen, _, _, window) = makeScreen()
        window.layoutIfNeeded() // the pills in the window: a tick skips what is off screen
        let stream = try #require(Self.firstView(UICollectionView.self, in: screen.view))

        #expect(screen.bottomAnchorSlack == 0)
        #expect(abs(stream.contentInset.top - SnapCommentsLayout.streamTopBreath) < 0.5)
        let edges = Self.contentBottomAndClearance(stream)
        #expect(edges.content < edges.clearance - 100, "guard: the transcript is short")
    }

    /// A transcript taller than the stream has no slack: exactly as before,
    /// on its newest message.
    @Test func aLongTranscriptWearsNoSlack() throws {
        let long = (0..<80).map { index in
            Self.message("m\(index)", daysBack: 0, minutes: Double(index), mine: index.isMultiple(of: 3))
        }
        let (screen, _, _, _) = makeScreen(phase: .content(long), anchorsShortStream: true)
        let stream = try #require(Self.firstView(UICollectionView.self, in: screen.view))

        #expect(screen.bottomAnchorSlack == 0)
        #expect(abs(stream.contentInset.top - SnapCommentsLayout.streamTopBreath) < 0.5)
        let tail = stream.contentSize.height + stream.adjustedContentInset.bottom - stream.bounds.height
        #expect(abs(stream.contentOffset.y - tail) < 1)
    }

    /// The keyboard up: the composer's travel is the slack's — the short
    /// transcript rises with it, still resting just above it — and settles
    /// back when the keyboard goes.
    @Test func aShortTranscriptRisesWithTheKeyboard() throws {
        let (screen, _, _, window) = makeScreen(anchorsShortStream: true)
        window.layoutIfNeeded() // the pills in the window: a tick skips what is off screen
        let stream = try #require(Self.firstView(UICollectionView.self, in: screen.view))
        let rest = try ComposerProbes.composerColumn(in: screen.view, space: window)
        let keyboard = ComposerProbes.fakeKeyboard(
            in: screen.view, for: rest.bar, top: screen.view.bounds.height + 100
        )
        screen.view.layoutIfNeeded()
        let restSlack = screen.bottomAnchorSlack
        let restClearance = stream.contentInset.bottom

        keyboard.constant = screen.view.bounds.height - 336
        screen.view.setNeedsLayout()
        screen.view.layoutIfNeeded()
        let travel = stream.contentInset.bottom - restClearance
        #expect(travel > 200, "guard: the keyboard moved the clearance")
        #expect(abs(screen.bottomAnchorSlack - (restSlack - travel)) < 1,
                "the slack did not absorb the travel: \(restSlack) → \(screen.bottomAnchorSlack), travel \(travel)")
        var edges = Self.contentBottomAndClearance(stream)
        #expect(abs(edges.content - edges.clearance) < 1, "the transcript did not rise with the composer")

        keyboard.constant = screen.view.bounds.height + 100
        screen.view.setNeedsLayout()
        screen.view.layoutIfNeeded()
        #expect(abs(screen.bottomAnchorSlack - restSlack) < 1)
        edges = Self.contentBottomAndClearance(stream)
        #expect(abs(edges.content - edges.clearance) < 1, "the transcript did not settle back")
    }

    /// The empty page is full height and centred: never anchored.
    @Test func anEmptyConversationWearsNoSlack() throws {
        let (screen, _, _, window) = makeScreen(phase: .content([]), anchorsShortStream: true)
        window.layoutIfNeeded()
        #expect(screen.bottomAnchorSlack == 0)
    }

    @Test func theSlackIsTheRoomLeftAboveTheContent() {
        #expect(StreamBottomAnchor.slack(viewport: 600, contentHeight: 200) == 400)
        #expect(StreamBottomAnchor.slack(viewport: 600, contentHeight: 600) == 0)
        #expect(StreamBottomAnchor.slack(viewport: 600, contentHeight: 900) == 0)
    }

    @Test func anEmptyConversationIsThePostsEmptyPage() throws {
        let (screen, _, _, _) = makeScreen(phase: .content([]))
        let stream = try #require(Self.firstView(UICollectionView.self, in: screen.view))
        #expect(stream.numberOfSections == 1)
        #expect(stream.cellForItem(at: IndexPath(item: 0, section: 0)) is CommentsEmptyPageCell)
    }

    @Test func theComposerIsThePostsAndSendsThroughTheDriver() throws {
        let (screen, driver, _, _) = makeScreen(prefill: "https://example.test/p/1")
        let bar = try #require(Self.firstView(CommentsInputBar.self, in: screen.view))
        #expect(bar.draftText == "https://example.test/p/1", "a shared link lands in the draft")
        bar.onSend?("On my way")
        #expect(driver.sent == ["On my way"])
    }

    /// ⚠️ A SWIPE ANSWERS A MESSAGE, NOT A TAP (#3043): the row's reply is
    /// wired and armed by the swipe (or the menu, or VoiceOver), and a tap
    /// on the body no longer begins at all — the stream's own tap takes it
    /// and puts the keys away.
    @Test func aMessageIsAnsweredBySwipeNotByTap() throws {
        let (screen, driver, _, _) = makeScreen()
        let stream = try #require(Self.firstView(UICollectionView.self, in: screen.view))
        let cell = try #require(stream.cellForItem(at: IndexPath(item: 0, section: 0)) as? ThreadRowCell)

        #expect(cell.row.canReply, "a delivered message in a full thread cannot be answered")
        #expect(cell.row.onRetry == nil, "a tap would do something on a delivered message")
        let tap = try #require(cell.row.gestureRecognizers?.first {
            $0 is UITapGestureRecognizer && $0.delegate === cell.row
        })
        #expect(!cell.row.gestureRecognizerShouldBegin(tap), "a tap on the body still begins: it would arm a reply")
        cell.row.onReply?()
        #expect(driver.replies == ["m1"])
        #expect(cell.row.accessibilityCustomActions?.map(\.name) == ["Reply"], "no VoiceOver Reply")
    }

    /// "Reply" stays in the message menu, the same action as the comment
    /// menu's; a message on its way or failed has none (#3043).
    @Test func theMessageMenuIsHeadedByReply() throws {
        let (screen, _, _, _) = makeScreen()
        let titles = screen.debugMenuTitles(for: "m1")
        #expect(titles.first == "Reply", "Reply does not head the message menu: \(titles)")
    }

    /// A conversation has nothing to like: no stake bubble over the pin. The
    /// composer is the screen's bottom bar (#2677): no toolbar, and the input
    /// row rests centred in the toolbar's zone over the home indicator, as
    /// the media page's footer row (`composerRestingLift`).
    @Test func theComposerHasNoStakeAndRestsWhereTheToolbarWas() throws {
        let (screen, _, _, window) = makeScreen()
        let composer = try ComposerProbes.composerColumn(in: screen.view, space: window)
        #expect(composer.stake == nil, "a like bubble over a conversation's pin")
        #expect(ComposerProbes.button(composer.bar, "Boost post")?.isHidden == true)
        #expect(screen.navigationController?.isToolbarHidden == true, "a toolbar under the composer")
        let bottomLine = screen.view.convert(
            CGPoint(x: 0, y: screen.view.bounds.height - screen.view.safeAreaInsets.bottom), to: window
        ).y
        let lift = ConversationThreadViewController.composerRestingLift
        #expect(abs(composer.field.maxY - (bottomLine - lift)) < 0.5,
                "the field ends at \(composer.field.maxY), not \(lift) pt over the home indicator's line \(bottomLine)")
        #expect(abs(lift - (SnapToolbarZone.height - CommentsInputBar.ownBubbleSide) / 2) < 0.01)
        #expect(composer.bar.debugRailButton.isHidden, "no column slot: the row's own bubble acts")
        #expect(composer.bar.debugShowsRowAction)
    }

    /// The composer's own bubble ends the input row, the field's height,
    /// right of the field — the emote button in every state (#2913: the
    /// send is the field's).
    @Test func theOwnBubbleEndsTheInputRow() throws {
        let (screen, _, _, window) = makeScreen()
        screen.view.layoutIfNeeded()
        let composer = try ComposerProbes.composerColumn(in: screen.view, space: window)
        let bubble = composer.bar.debugRowActionButton.convert(composer.bar.debugRowActionButton.bounds, to: window)
        #expect(composer.stake == nil)
        #expect(abs(bubble.maxY - composer.field.maxY) < 0.5, "\(bubble) vs field \(composer.field)")
        #expect(bubble.minX >= composer.field.maxX, "the bubble overlaps the field")
        #expect(composer.bar.debugRowActionButton.accessibilityLabel == "Emotes")
        #expect(composer.bar.debugOwnBubbleSymbol == CommentsInputBar.emoteSymbol)
    }

    /// Keyboard up, the input row rides it — the field and its own bubble,
    /// `sm` over it — and the stream clears the risen row, not the resting
    /// bar.
    @Test func theKeyboardLiftsTheInputRowAndItsBubble() throws {
        let (screen, _, _, window) = makeScreen()
        let rest = try ComposerProbes.composerColumn(in: screen.view, space: window)
        let stream = try #require(Self.firstView(UICollectionView.self, in: screen.view))
        let restInset = stream.contentInset.bottom
        let keyboard = ComposerProbes.fakeKeyboard(
            in: screen.view, for: rest.bar, top: screen.view.bounds.height + 100
        )
        screen.view.layoutIfNeeded()
        let settled = try ComposerProbes.composerColumn(in: screen.view, space: window)
        #expect(settled.field == rest.field, "no keyboard moved the field: \(settled.field) vs \(rest.field)")

        let keyboardTop = screen.view.bounds.height - 336
        keyboard.constant = keyboardTop
        screen.view.setNeedsLayout()
        screen.view.layoutIfNeeded()
        let up = try ComposerProbes.composerColumn(in: screen.view, space: window)
        let keyboardTopInWindow = screen.view.convert(CGPoint(x: 0, y: keyboardTop), to: window).y
        #expect(abs(up.field.maxY - (keyboardTopInWindow - Spacing.sm)) < 0.5)
        let bubble = up.bar.debugRowActionButton.convert(up.bar.debugRowActionButton.bounds, to: window)
        #expect(abs(bubble.maxY - up.field.maxY) < 0.5, "the bubble stayed under the keyboard: \(bubble)")
        #expect(bubble.minX >= up.field.maxX)
        #expect(stream.contentInset.bottom > restInset + 200,
                "the stream clears the resting bar (\(stream.contentInset.bottom)), not the risen row")
    }

    /// A conversation is live: no pull-to-refresh, no loader over the thread.
    @Test func theThreadHasNoPullToRefresh() throws {
        let (screen, _, _, _) = makeScreen()
        let stream = try #require(Self.firstView(UICollectionView.self, in: screen.view))
        #expect(stream.refreshControl == nil)
        #expect(Self.firstView(UIRefreshControl.self, in: screen.view) == nil)
        let (preview, _, _, _) = makeScreen(mode: .preview)
        #expect(Self.firstView(UIRefreshControl.self, in: preview.view) == nil)
    }

    /// The pin is the inbox's, in the top bar (#2677): a tap goes to the
    /// driver, and what the driver reports — from here or from the inbox —
    /// is the glyph, filled when pinned. The field's send is never a pin.
    @Test func thePinPinsThroughTheDriverFromTheBar() throws {
        let (screen, driver, _, _) = makeScreen()
        let bar = try #require(Self.firstView(CommentsInputBar.self, in: screen.view))
        let pin = screen.debugPinItem
        #expect(pin.accessibilityLabel == "Pin conversation")
        #expect(pin.image == AppSymbol.bookmark.image())

        // Through the bar item's own action.
        pin.primaryAction?.performWithSender(nil, target: nil)
        #expect(driver.pinned == true)
        #expect(pin.accessibilityLabel == "Unpin conversation")
        #expect(pin.image == AppSymbol.bookmarkFill.image())
        #expect(screen.debugBarItems.first { $0.identifier == "conversation.pin" } === pin, "the pin left the top bar")

        bar.draftText = "On my way"
        bar.debugFieldSend.sendActions(for: .primaryActionTriggered)
        #expect(driver.sent == ["On my way"])
        #expect(driver.pinned == true, "a send is not a pin")

        // Unpinned from elsewhere (the inbox's menu): the glyph follows.
        driver.onPinnedChange?(false)
        #expect(pin.accessibilityLabel == "Pin conversation")
    }

    /// A draft conversation has nothing to pin yet: the pin is drawn, quiet;
    /// the send never waits on it.
    @Test func aDraftConversationsPinWaitsForTheConversation() throws {
        let (screen, driver, _, _) = makeScreen()
        driver.onPinnedChange?(nil)
        let bar = try #require(Self.firstView(CommentsInputBar.self, in: screen.view))
        #expect(screen.debugPinItem.isEnabled == false)
        bar.draftText = "Hi"
        #expect(bar.debugFieldSend.isEnabled, "send is never held back by the pin")
    }

    /// A draft is sendable with the keyboard down (a shared link or an emote
    /// lands in the field to be sent) from the field's send, and the own
    /// bubble is the emote button in every state, keyboard up or down.
    @Test func aDraftIsSendableWithTheKeyboardDown() throws {
        let (screen, driver, _, _) = makeScreen()
        let bar = try #require(Self.firstView(CommentsInputBar.self, in: screen.view))
        let action = bar.debugFieldSend

        // Empty, keyboard down: the emote button, no send.
        #expect(bar.debugOwnBubbleSymbol == CommentsInputBar.emoteSymbol)
        #expect(!bar.debugShowsFieldSend)

        // A draft with the keyboard down: SEND, in the field.
        bar.draftText = "https://example.test/p/1"
        #expect(bar.debugShowsFieldSend)
        #expect(action.isEnabled)
        #expect(bar.debugOwnBubbleSymbol == CommentsInputBar.emoteSymbol)

        // Keyboard up over the draft: still send.
        bar.setKeyboardOpen(true)
        #expect(bar.debugShowsFieldSend)

        // Emptied with the keyboard up: no send — no dismiss-keyboard face.
        bar.draftText = ""
        #expect(!bar.debugShowsFieldSend)
        #expect(bar.debugOwnBubbleSymbol == CommentsInputBar.emoteSymbol)
        #expect(bar.subviews.compactMap { $0 as? UIButton }.allSatisfy { $0.accessibilityLabel != "Dismiss keyboard" })

        bar.draftText = "Sent with the keyboard down"
        bar.setKeyboardOpen(false)
        action.sendActions(for: .primaryActionTriggered)
        #expect(driver.sent == ["Sent with the keyboard down"])
    }

    /// ⚠️ NO SPINNER IN THE FIELD (#886): the sent message's own bubble says
    /// it is on its way, so the composer is ready for the next one the
    /// moment a text leaves — emptied, wearing the emote button, never busy.
    @Test func theComposerIsReadyTheMomentATextLeaves() throws {
        let (screen, driver, _, _) = makeScreen()
        let bar = try #require(Self.firstView(CommentsInputBar.self, in: screen.view))
        let action = bar.debugFieldSend

        bar.draftText = "One"
        action.sendActions(for: .primaryActionTriggered)
        #expect(bar.draftText.isEmpty)
        #expect(bar.isSending == false, "the composer waits on the send")
        #expect(action.configuration?.showsActivityIndicator == false, "a spinner in the field")
        #expect(bar.debugOwnBubbleSymbol == CommentsInputBar.emoteSymbol)
        #expect(action.isEnabled)

        bar.draftText = "Two"
        #expect(action.configuration?.showsActivityIndicator == false)
        action.sendActions(for: .primaryActionTriggered)
        #expect(driver.sent == ["One", "Two"], "the next text was held back")
    }

    /// The top bar: [‹] [peer pill] … [pin] (#3041, after #2677) — the pill
    /// the one LEADING item, the back button kept beside it; the trailing
    /// run the pin (and the bell) alone. No footer, no ⋯, no day bubble, no
    /// emote strip (the composer's emote button is the way to emotes).
    @Test func thePeerPillLeadsAfterTheBackButton() throws {
        let (screen, _, _, _) = makeScreen()
        let leading = screen.navigationItem.leftBarButtonItems ?? []
        #expect(leading.count == 1 && leading.first?.customView is SnapAuthorIdentityView, "the bar leads with \(leading)")
        #expect(screen.navigationItem.leftItemsSupplementBackButton, "the pill took the back button's place")
        let trailing = screen.navigationItem.rightBarButtonItems ?? []
        #expect(!trailing.contains { $0.customView != nil }, "the pill is still in the trailing run")
        #expect(trailing.allSatisfy { $0 === screen.debugPinItem || $0 === screen.debugMuteItem },
                "the trailing run holds \(trailing.compactMap(\.identifier))")
        let items = screen.debugBarItems
        #expect(!items.contains { $0.accessibilityLabel == "More actions" }, "⋯ is back")
        #expect(screen.toolbarItems?.isEmpty ?? true, "the footer holds \(screen.toolbarItems?.compactMap(\.identifier) ?? [])")
    }

    @Test func aPeekHasNoComposerNoFooterAndNoMenu() throws {
        let (screen, _, _, _) = makeScreen(mode: .preview)
        let stream = try #require(Self.firstView(UICollectionView.self, in: screen.view))
        #expect(Self.firstView(CommentsInputBar.self, in: screen.view) == nil)
        #expect(screen.toolbarItems?.isEmpty ?? true)
        #expect(!stream.interactions.contains { $0 is UIContextMenuInteraction })
    }

    // MARK: - #1929: scrolled away, the way back floats over the composer

    private static let longTranscript = (0..<80).map { index in
        message("long\(index)", daysBack: 0, minutes: Double(index), mine: index.isMultiple(of: 2))
    }

    /// The reader scrolls more than a screen up: the way back floats over the
    /// composer (the owner, 2026-11-07, Telegram's); a tap goes back to the
    /// newest message, and it goes.
    @Test func scrolledAwayTheWayBackFloatsOverTheComposer() async throws {
        let (screen, _, _, window) = makeScreen(phase: .content(Self.longTranscript))
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        let bottom = screen.debugBottomOffset
        try #require(bottom > 1500, "the premise: a transcript several screens long")
        #expect(!screen.debugShowsReturnButton)

        // A programmatic move (a quote jump) never shows it.
        screen.debugScroll(to: bottom - 1200, userScroll: false)
        #expect(!screen.debugShowsReturn)
        // The reader's own scroll does.
        screen.debugScroll(to: bottom - 1200, userScroll: true)
        #expect(screen.debugShowsReturn)
        #expect(screen.debugShowsReturnButton)

        let away = screen.debugStreamOffset
        screen.debugTapReturn()
        // On the outcome, not a fixed second: the animated scroll moves on
        // display ticks, which a starved CI host hands out late (#2173's
        // run: still at `away` after the second, the test 389 s long).
        let deadline = ContinuousClock.now + .seconds(20)
        while screen.debugStreamOffset <= away, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(
            screen.debugStreamOffset > away,
            """
            the tap did not head for the newest message: offset \(screen.debugStreamOffset), away \(away), \
            bottom then \(bottom), now \(screen.debugBottomOffset), way back shown \(screen.debugShowsReturnButton), \
            window key \(window.isKeyWindow)
            """
        )
        // Arriving there — as the animation's scroll callbacks report it.
        screen.debugScroll(to: bottom, userScroll: false)
        #expect(!screen.debugShowsReturn, "back at the newest message, the way back stayed")
    }

    /// A voice take in the field's place: the lock rises over the held
    /// bubble, where the way back floats — it gives the column up, and takes
    /// it back once the take is gone. Apart from the tap's test: the take's
    /// strip re-lays the composer, and the tap after it never scrolled on
    /// CI's iOS 26 (#2173).
    @Test func theWayBackGivesTheLockItsColumn() throws {
        let (screen, _, _, window) = makeScreen(phase: .content(Self.longTranscript))
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        let bottom = screen.debugBottomOffset
        try #require(bottom > 1500, "the premise: a transcript several screens long")
        screen.debugComposeBar.showVoiceOverlay(VoiceRecordingStrip())
        window.layoutIfNeeded()
        screen.debugScroll(to: bottom - 1200, userScroll: true)
        try #require(screen.debugShowsReturn, "the premise: scrolled away")
        #expect(!screen.debugShowsReturnButton, "the way back stood over the lock's column")
        screen.debugComposeBar.showVoiceOverlay(nil)
        #expect(screen.debugShowsReturnButton, "the way back did not come back after the take")
        window.layoutIfNeeded()
        // Back at the newest message, and away again mid-fade: it shows.
        screen.debugScroll(to: bottom, userScroll: false)
        #expect(!screen.debugShowsReturn)
        screen.debugScroll(to: bottom - 1200, userScroll: true)
        // The model value: where the fade now heads.
        #expect(screen.debugShowsReturnButton && screen.debugReturnButtonAlpha > 0.99,
                "shown again mid-fade, the way back stayed invisible")
    }

    /// The composer has no column (#2308: the conversation's contract): its
    /// own bubble is the emote button and the send, and the pin is the top
    /// bar's (#2677).
    @Test func theComposersOwnBubbleAndThePinInTheBar() throws {
        let (screen, driver, _, window) = makeScreen(phase: .content(Self.longTranscript))
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        #expect(screen.debugRailFace == .noSlot)
        #expect(screen.debugComposeBar.configuration.column == .none)
        #expect(screen.debugComposeBar.debugShowsRowAction)
        #expect(screen.debugBarItems.contains { $0 === screen.debugPinItem })
        #expect(screen.toolbarItems?.contains { $0 === screen.debugPinItem } != true)
        #expect(screen.debugPinItem.isEnabled)
        screen.debugTapPin()
        #expect(driver.pinned == true, "the bar's pin did not pin the conversation")
    }

}
