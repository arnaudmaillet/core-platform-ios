import CoreModels
import CoreStorage
import DesignSystem
import EntityStore
import Foundation
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import Chat
@testable import ThreadKit
@testable import PostSurfaces

/// The thread's send states and bell (#719): a text on its way shows a spinner
/// in its time's place at full ink (#919), a failed one a red mark that retries on a tap,
/// and the bar's bell mutes the conversation through the driver.
@MainActor
struct ConversationThreadSendAndMuteTests {
    private final class Driver: ConversationThreadDriving {
        var onPhaseChange: ((ConversationThreadPhase) -> Void)?
        var onPeerChange: ((ConversationThreadPerson) -> Void)?
        var onViewerChange: ((ConversationThreadPerson) -> Void)?
        var onReplyStateChange: ((ConversationThreadReplyDraft?) -> Void)?
        var onActionNotice: ((String, String) -> Void)?
        var onPinnedChange: ((Bool?) -> Void)?
        var onMutedChange: ((Bool?) -> Void)?
        var onLoadingOlderChange: ((Bool) -> Void)?

        var initial: ConversationThreadPhase
        /// What the inbox would say about the mute; nil is a draft.
        var muted: Bool?
        private(set) var retried: [String] = []
        private(set) var replies: [String] = []

        init(initial: ConversationThreadPhase, muted: Bool?) {
            self.initial = initial
            self.muted = muted
        }

        func viewDidLoad() {
            onPeerChange?(ConversationThreadPerson(id: ProfileID("them"), name: "Ava", avatarURL: nil))
            onMutedChange?(muted)
            onPhaseChange?(initial)
        }
        func refresh() {}
        func send(_ text: String) {}
        func beginReply(to messageID: String) { replies.append(messageID) }
        func cancelReply() {}
        func forward(_ messageID: String) {}
        private(set) var deleted: [String] = []
        func delete(_ messageID: String) { deleted.append(messageID) }
        private(set) var identityTaps = 0
        func didTapIdentity() { identityTaps += 1 }
        func togglePinned() {}
        func retry(_ messageID: String) { retried.append(messageID) }
        func toggleMuted() {
            guard let muted else { return }
            self.muted = !muted
            onMutedChange?(self.muted)
        }
        private(set) var mutes: [(muted: Bool, until: Date?)] = []
        /// The server's answers not given yet, oldest first: a test answers
        /// them with `answerMute(_:)`.
        private var pendingMutes: [@MainActor (Bool) -> Void] = []
        func setMuted(_ muted: Bool, until: Date?, completion: @escaping @MainActor (Bool) -> Void) {
            mutes.append((muted, until))
            let before = self.muted
            self.muted = muted
            onMutedChange?(muted)
            pendingMutes.append { [weak self] confirmed in
                if !confirmed, let self {
                    self.muted = before
                    self.onMutedChange?(before)
                }
                completion(confirmed)
            }
        }
        /// The server answers the oldest pending mute.
        func answerMute(_ confirmed: Bool) {
            guard !pendingMutes.isEmpty else { return }
            pendingMutes.removeFirst()(confirmed)
        }
    }

    private static func message(
        _ id: String, mine: Bool, minutes: Double, delivery: ConversationThreadDelivery = .sent
    ) -> ConversationThreadMessage {
        ConversationThreadMessage(
            id: id, senderID: ProfileID(mine ? "me" : "them"), body: "Message \(id)",
            sentAt: Calendar.current.startOfDay(for: Date()).addingTimeInterval(minutes * 60),
            isMine: mine, quote: nil, delivery: delivery
        )
    }

    /// `loaderDelay`: the sending loader shows at once by default here, as
    /// the tests below read it; the app's own delay is pinned on its own.
    private func makeScreen(
        phase: ConversationThreadPhase, muted: Bool? = false, loaderDelay: TimeInterval = 0
    ) -> (ConversationThreadViewController, Driver, UIWindow) {
        let driver = Driver(initial: phase, muted: muted)
        let screen = ConversationThreadViewController(
            driver: driver, mode: .full, prefill: "",
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            presence: SectionPresenceStore(scope: StorageScope()),
            voicePlayed: VoicePlayedStore(scope: StorageScope())
        )
        screen.sendingLoaderDelay = loaderDelay
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = UINavigationController(rootViewController: screen)
        window.isHidden = false
        screen.view.layoutIfNeeded()
        return (screen, driver, window)
    }

    /// The bell, in the top bar since #2677.
    private func bell(_ screen: ConversationThreadViewController) -> UIBarButtonItem? {
        screen.debugBarItems.first { $0.accessibilityLabel == "Notifications" }
    }

    private func cells(in view: UIView) -> [ThreadRowCell] {
        if let cell = view as? ThreadRowCell { return [cell] }
        return view.subviews.flatMap { cells(in: $0) }
    }

    private func cell(_ body: String, in screen: ConversationThreadViewController) -> ThreadRowCell? {
        cells(in: screen.view).first { $0.row.bodyTextLabel.text == body }
    }

    // MARK: - The opening (#2121)

    /// A long conversation opens on its newest message having built only the
    /// rows around it: the first layout is aimed at the estimated tail, so
    /// the top of the transcript is never built and measured for a screen
    /// that does not show it.
    @Test func aLongConversationOpensAtItsTailBuildingOnlyItsRows() throws {
        let messages = (0..<40).map { Self.message("m\($0)", mine: $0.isMultiple(of: 2), minutes: Double($0)) }
        let (screen, _, window) = makeScreen(phase: .content(messages))
        defer { window.isHidden = true }
        screen.view.layoutIfNeeded()

        #expect(screen.debugConfiguredIDs.contains("m39"), "the newest message was not built")
        #expect(!screen.debugConfiguredIDs.contains("m0"),
                "the opening built the top of the transcript: \(screen.debugConfiguredIDs)")
        #expect(screen.debugConfiguredIDs.count < messages.count / 2,
                "\(screen.debugConfiguredIDs.count) of \(messages.count) rows built for one screen")
        let newest = try #require(cell("Message m39", in: screen))
        let frame = newest.convert(newest.bounds, to: screen.view)
        #expect(frame.minY >= 0 && frame.maxY <= screen.view.bounds.height,
                "the newest message is not on screen: \(frame)")
    }

    // MARK: - The bell

    /// The bell stands on the footer between the pin and ⋯ (#2305) and
    /// follows the mute, wherever it was changed; a tap goes to the driver.
    @Test func theBellMutesThroughTheDriver() throws {
        let (screen, driver, window) = makeScreen(phase: .content([Self.message("m1", mine: false, minutes: 1)]))
        defer { window.isHidden = true }
        let item = try #require(bell(screen), "no bell in the top bar")
        let ids = screen.debugBarItems.compactMap(\.identifier)
        #expect(ids.last == ConversationThreadViewController.bellID, "the bell does not end the run: \(ids)")
        #expect(!(screen.toolbarItems ?? []).contains { $0 === item }, "the bell is still on the footer")
        #expect(item.image == BarItems.glyph(AppSymbol.bell.image()))
        #expect(item.accessibilityValue == "On")

        #expect(item.primaryAction != nil, "the bell does nothing")
        driver.toggleMuted()
        #expect(driver.muted == true)
        let muted = try #require(bell(screen))
        #expect(muted.image == BarItems.glyph(AppSymbol.bellSlash.image()))
        #expect(muted.accessibilityValue == "Muted")

        // Unmuted from elsewhere (the inbox's menu): the glyph follows.
        driver.onMutedChange?(false)
        #expect(bell(screen)?.image == BarItems.glyph(AppSymbol.bell.image()))
    }

    // MARK: - The header (#738)

    /// No points badge: the pill, the pin and the bell are all that trails
    /// (#2677) — the pill the one custom view.
    @Test func theHeaderHasNoPointsBadge() {
        let (screen, _, window) = makeScreen(phase: .content([Self.message("m1", mine: false, minutes: 1)]))
        defer { window.isHidden = true }
        let customViews = screen.debugBarItems.compactMap(\.customView)
        #expect(!customViews.contains { $0 is WalletBadgeButton }, "the points badge is still in the bar")
        #expect(customViews.count == 1 && customViews.first is SnapAuthorIdentityView, "the bar holds \(customViews)")
    }

    /// No title in the centre (#750, over #738): the correspondent is the
    /// top bar's pill (#2677). The screen keeps their name for VoiceOver.
    @Test func theHeaderShowsNoTitle() {
        let (screen, driver, window) = makeScreen(phase: .content([Self.message("m1", mine: false, minutes: 1)]))
        defer { window.isHidden = true }
        #expect(screen.navigationItem.titleView == nil)
        #expect(screen.navigationItem.title == nil, "the bar draws a title")
        driver.onPeerChange?(ConversationThreadPerson(id: ProfileID("them"), name: "Ava Moreau", avatarURL: nil))
        #expect(screen.navigationItem.title == nil, "the bar draws the correspondent")
        #expect(screen.view.accessibilityLabel == "Conversation with Ava Moreau", "VoiceOver lost the correspondent")
    }

    // MARK: - The bell's transition, durations and toast (#729)

    /// ⚠️ ONE ITEM FOR BOTH STATES, ITS GLYPH REPLACED IN PLACE (#2143):
    /// an item per state morphed through an empty bubble. The bubble stays;
    /// the symbol, the spoken value and the menu follow the mute.
    @Test func theBellIsOneItemWhoseGlyphFollowsTheMute() throws {
        let (screen, driver, window) = makeScreen(phase: .content([Self.message("m1", mine: false, minutes: 1)]))
        defer { window.isHidden = true }
        let on = try #require(bell(screen))
        #expect(on.image == BarItems.glyph(AppSymbol.bell.image()))
        #expect(on.accessibilityValue == "On")
        driver.toggleMuted()
        let off = try #require(bell(screen))
        #expect(on === off, "a new item per state: the glass morphs through an empty bubble")
        #expect(off.identifier == ConversationThreadViewController.bellID)
        #expect(off.image == BarItems.glyph(AppSymbol.bellSlash.image()))
        #expect(off.accessibilityValue == "Muted")
        #expect(off.menu?.children.first?.title == "Unmute", "the menu did not follow the mute")
    }

    /// A long press offers the durations; each mutes until that time.
    @Test func theLongPressMenuOffersDurations() throws {
        let (screen, _, window) = makeScreen(phase: .content([Self.message("m1", mine: false, minutes: 1)]))
        defer { window.isHidden = true }
        let menu = try #require(bell(screen)?.menu, "the bell has no long-press menu")
        let titles = Self.leafTitles(menu)
        #expect(titles == ConversationThreadViewController.muteDurations.map(\.title))
        #expect(ConversationThreadViewController.muteDurations.map(\.seconds) == [3_600, 28_800, 86_400, 604_800, nil])
    }

    /// Muted, the menu leads with Unmute.
    @Test func aMutedBellOffersUnmuteFirst() throws {
        let (screen, _, window) = makeScreen(phase: .content([Self.message("m1", mine: false, minutes: 1)]), muted: true)
        defer { window.isHidden = true }
        let menu = try #require(bell(screen)?.menu)
        #expect(Self.leafTitles(menu).first == "Unmute")
    }

    private static func leafTitles(_ menu: UIMenu) -> [String] {
        menu.children.flatMap { element -> [String] in
            if let sub = element as? UIMenu { return leafTitles(sub) }
            return [element.title]
        }
    }

    /// Muting says so at the foot of the screen, as signing in does — once
    /// the server has written it (#802), never on the tap.
    @Test func muteShowsAToastOnceTheServerAnswers() throws {
        let (screen, driver, window) = makeScreen(phase: .content([Self.message("m1", mine: false, minutes: 1)]))
        defer { window.isHidden = true }
        #expect(bell(screen)?.primaryAction != nil)
        screen.debugTapBell()
        #expect(driver.mutes.last?.muted == true)
        #expect(driver.mutes.last?.until == nil, "a tap mutes until turned back on")
        #expect(Self.firstToast(in: screen.view) == nil, "the mute was confirmed before the server answered")
        driver.answerMute(true)
        let toast = try #require(Self.firstToast(in: screen.view), "no toast confirmed the mute")
        #expect(toast.style == .confirmation)

        // A duration mutes until that time.
        screen.debugPickMuteDuration(0)
        let until = try #require(driver.mutes.last?.until, "a duration muted for ever")
        #expect(abs(until.timeIntervalSinceNow - 3_600) < 5)
    }

    /// Undo on the mute's toast: the bar holds exactly the items it had,
    /// and no toast ever stood among them (#1420, #2143).
    @Test func undoingTheMuteBringsBackExactlyTheBarsItems() throws {
        let (screen, driver, window) = makeScreen(phase: .content([Self.message("m1", mine: false, minutes: 1)]))
        defer { window.isHidden = true }
        let before = screen.debugBarItems.map(\.identifier)
        screen.debugTapBell()
        driver.answerMute(true)
        let isToast: (UIBarButtonItem) -> Bool = { $0.customView is ToastView }
        #expect(!screen.debugBarItems.contains(where: isToast), "a toast took the bar")
        #expect(!(screen.navigationItem.rightBarButtonItems ?? []).contains(where: isToast), "a toast took the bar")
        let toast = try #require(Self.firstToast(in: screen.view), "no toast confirmed the mute")
        // Its Undo, through the toast's own action path.
        toast.debugTapAction()
        driver.answerMute(true)
        let after = screen.debugBarItems
        #expect(after.map(\.identifier) == before, "the bar did not get back the items it had: \(after.map(\.identifier))")
        #expect(bell(screen)?.image == BarItems.glyph(AppSymbol.bell.image()), "Undo did not turn the notifications back on")
    }

    /// A message's Copy says so (#803): the pasteboard is off-screen.
    @Test func copyingAMessageShowsACopiedToast() throws {
        let (screen, _, window) = makeScreen(phase: .content([Self.message("m1", mine: false, minutes: 1)]))
        defer { window.isHidden = true }
        #expect(Self.firstToast(in: screen.view) == nil)
        screen.confirmCopied()
        #expect(Self.firstToast(in: screen.view)?.style == .confirmation, "the copy said nothing")
    }

    /// A refused mute rolls the bell back, and says it failed (#802).
    @Test func aRefusedMuteRollsBackWithAFailureToast() throws {
        let (screen, driver, window) = makeScreen(phase: .content([Self.message("m1", mine: false, minutes: 1)]))
        defer { window.isHidden = true }
        screen.debugTapBell()
        #expect(bell(screen)?.image == BarItems.glyph(AppSymbol.bellSlash.image()), "the bell waited for its answer")
        driver.answerMute(false)
        #expect(bell(screen)?.image == BarItems.glyph(AppSymbol.bell.image()), "the refused mute stayed on")
        let toast = try #require(Self.firstToast(in: screen.view), "the refusal was silent")
        #expect(toast.style == .failure)
    }

    /// The bell changes AT ONCE (#2143): no toast takes its place in the
    /// bar, so it shows the change on the tap (#2116's rule), and its toast
    /// says what happened once the server answered. A second tap while the
    /// write is on its way does nothing.
    @Test func theBellChangesAtOnceBesideItsToast() throws {
        let (screen, driver, window) = makeScreen(phase: .content([Self.message("m1", mine: false, minutes: 1)]))
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        try #require(screen.view.window != nil)
        screen.debugTapBell()
        #expect(driver.muted == true, "the write did not go out")
        #expect(bell(screen)?.image == BarItems.glyph(AppSymbol.bellSlash.image()), "the bell waited for its toast")
        screen.debugTapBell()
        #expect(driver.mutes.count == 1, "a second tap went out while the first was on its way")

        driver.answerMute(true)
        let shown = screen.debugBarItems
        #expect(!shown.contains { $0.customView is ToastView }, "a toast took the bell's place")
        #expect(bell(screen)?.image == BarItems.glyph(AppSymbol.bellSlash.image()), "the bell left with its toast")
        let toast = try #require(Self.firstToast(in: screen.view), "no toast confirmed the mute")

        // Unmuting: at once too.
        toast.debugDismiss()
        screen.debugTapBell()
        #expect(bell(screen)?.image == BarItems.glyph(AppSymbol.bell.image()), "the bell waited for its toast")
        driver.answerMute(true)
        #expect(bell(screen)?.image == BarItems.glyph(AppSymbol.bell.image()))
    }

    private static func firstToast(in view: UIView) -> ToastView? {
        guard let window = view.window, window !== view else { return firstToast(under: view) }
        return firstToast(under: window)
    }

    private static func firstToast(under view: UIView) -> ToastView? {
        if let toast = view as? ToastView, !toast.isDismissing { return toast }
        for subview in view.subviews {
            if let toast = firstToast(under: subview) { return toast }
        }
        return nil
    }

    /// A draft has nothing to mute: no bell until there is a conversation —
    /// then it joins the footer between the pin and ⋯ (#2305).
    @Test func aDraftHasNoBell() {
        let (screen, driver, window) = makeScreen(phase: .content([]), muted: nil)
        defer { window.isHidden = true }
        #expect(bell(screen) == nil)
        #expect(screen.debugMuteItem == nil)
        driver.onMutedChange?(false)
        #expect(bell(screen) != nil, "the resolved conversation got no bell")
        #expect(screen.debugMuteItem === bell(screen))
        let ids = screen.debugBarItems.compactMap(\.identifier)
        #expect(ids == ["conversation.peer-pill", "conversation.pin", ConversationThreadViewController.bellID], "the top bar reads \(ids)")
    }

    // MARK: - Sending

    /// A text on its way is drawn at FULL INK (#919): the loader in its
    /// time's place is the only sign it is pending. Delivered, plain.
    @Test func aTextOnItsWayIsAtFullInkWithALoaderForItsTime() throws {
        let sending = Self.message("p1", mine: true, minutes: 2, delivery: .sending)
        let (screen, driver, window) = makeScreen(phase: .content([Self.message("m1", mine: false, minutes: 1), sending]))
        defer { window.isHidden = true }
        let row = try #require(cell("Message p1", in: screen), "the pending text is not drawn")
        #expect(row.delivery == .sending)
        // Every layer between the cell and the text: none is faded. (The
        // arrival's rise animates the content view's PRESENTATION only; its
        // model value is already full ink.)
        #expect(row.row.alpha == 1, "the pending row is faded: \(row.row.alpha)")
        #expect(row.contentView.alpha == 1, "the pending cell is faded: \(row.contentView.alpha)")
        #expect(row.row.bodyTextLabel.alpha == 1)
        #expect(row.row.bodyTextLabel.textColor == .label)
        // The time slot holds the loader, not the time.
        #expect(row.sendingSpinnerView.isAnimating, "no loader while pending")
        #expect(row.row.headerTextLabel.text == "You · ",
                "the time shows while pending: \(row.row.headerTextLabel.text ?? "-")")
        #expect(row.accessibilityValue == "Sending")

        let other = try #require(cell("Message m1", in: screen))
        #expect(other.delivery == nil, "someone else's message wears a delivery")

        driver.onPhaseChange?(.content([
            Self.message("m1", mine: false, minutes: 1),
            ConversationThreadMessage(
                id: "t1", senderID: ProfileID("me"), body: "Message p1", sentAt: sending.sentAt,
                isMine: true, quote: nil
            )
        ]))
        screen.view.layoutIfNeeded()
        let delivered = try #require(cell("Message p1", in: screen))
        #expect(delivered.delivery == nil)
        #expect(cells(in: screen.view).filter { $0.row.bodyTextLabel.text == "Message p1" }.count == 1)
    }

    /// A failed text says so, and a tap sends it again rather than answering it.
    @Test func aFailedTextRetriesOnATap() throws {
        let (screen, driver, window) = makeScreen(phase: .content([
            Self.message("p1", mine: true, minutes: 2, delivery: .failed)
        ]))
        defer { window.isHidden = true }
        let row = try #require(cell("Message p1", in: screen))
        #expect(row.delivery == .failed)
        #expect(row.row.alpha == 1)
        row.row.onRetry?()
        #expect(driver.retried == ["p1"])
        #expect(driver.replies.isEmpty, "a failed message was answered instead of retried")
        // No reply of any kind on a failed message (#3043): no swipe, no
        // menu item, no VoiceOver action.
        #expect(!row.row.canReply)
        #expect(row.row.accessibilityCustomActions == nil)
        #expect(!screen.debugMenuTitles(for: "p1").contains("Reply"))
    }

    // MARK: - No flicker (#725)

    /// A look budget, not a deadline: every wait here is positive and returns
    /// the moment its condition holds, so the budget only matters on a starved
    /// runner, where each 5 ms look stretches and a 400-look budget (2 s on
    /// paper) ran out before a delayed read landed (#966).
    private func settle(attempts: Int = 6_000, _ condition: () -> Bool) async -> Bool {
        for _ in 0..<attempts {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return condition()
    }

    /// ⚠️ Sending re-draws the sent row and nothing else: the rest of the
    /// transcript used to be reconfigured on every render — avatars back to
    /// initials, emotes restarted — and the whole screen blinked.
    @Test func sendingRedrawsOnlyTheSentRow() async throws {
        let them = Self.message("m1", mine: false, minutes: 1)
        let mine = Self.message("m2", mine: true, minutes: 2)
        let (screen, driver, window) = makeScreen(phase: .content([them, mine]))
        defer { window.isHidden = true }
        screen.debugConfiguredIDs = []

        let pending = Self.message("p1", mine: true, minutes: 3, delivery: .sending)
        driver.onPhaseChange?(.content([them, mine, pending]))
        screen.view.layoutIfNeeded()
        #expect(cell("Message p1", in: screen) != nil)

        let delivered = ConversationThreadMessage(
            id: "t1", senderID: ProfileID("me"), body: "Message p1", sentAt: pending.sentAt, isMine: true, quote: nil
        )
        driver.onPhaseChange?(.content([them, mine, delivered]))
        #expect(await settle {
            screen.view.layoutIfNeeded()
            return screen.debugConfiguredIDs.contains("t1")
        }, "the delivered message never landed")
        #expect(Set(screen.debugConfiguredIDs).isSubset(of: ["p1", "t1"]),
                "sending re-drew other rows: \(screen.debugConfiguredIDs)")

        // A real change still reaches the rows it concerns: the peer's new
        // name re-signs their messages, not the viewer's.
        screen.debugConfiguredIDs = []
        driver.onPeerChange?(ConversationThreadPerson(id: ProfileID("them"), name: "Ava M.", avatarURL: nil))
        screen.view.layoutIfNeeded()
        #expect(screen.debugConfiguredIDs.contains("m1"))
        #expect(!screen.debugConfiguredIDs.contains("m2"))
        #expect(!screen.debugConfiguredIDs.contains("t1"))
    }

    /// Delivered mid bounce-in: the spinner scales out at once, on the row
    /// still rising, and the delivered row then lands plainly in its place.
    ///
    /// ⚠️ THE RISE'S CLOCK IS STOPPED. On the media clock, a starved runner
    /// took more than the rise's 0.45 s to get from the send to the delivery,
    /// so the delivery was no longer "mid-rise" and took the plain swap
    /// (CI run 38083564047).
    @Test func aDeliveryMidBounceScalesTheSpinnerOutAtOnce() async throws {
        let them = Self.message("m1", mine: false, minutes: 1)
        let (screen, driver, window) = makeScreen(phase: .content([them]))
        defer { window.isHidden = true }
        let sentAt: CFTimeInterval = 1_000
        screen.mediaTime = { sentAt }
        let pending = Self.message("p1", mine: true, minutes: 3, delivery: .sending)
        driver.onPhaseChange?(.content([them, pending]))
        screen.view.layoutIfNeeded()
        let rising = try #require(cell("Message p1", in: screen))
        #expect(rising.isBouncingInSpinner)
        // Mid-rise and pending: full ink (#919) — the rise is the only fade.
        #expect(rising.row.alpha == 1, "the rising pending row is faded")

        driver.onPhaseChange?(.content([them, ConversationThreadMessage(
            id: "t1", senderID: ProfileID("me"), body: "Message p1", sentAt: pending.sentAt, isMine: true, quote: nil
        )]))
        #expect(rising.isScalingOutSpinner, "the spinner waited for the rise before leaving")
        #expect(!rising.isBouncingInSpinner)
        #expect(rising.row.alpha == 1)

        // The rise lands: the held delivery swaps the row in.
        screen.mediaTime = { sentAt + ThreadRowCell.arrivalDuration + 1 }
        screen.debugConfiguredIDs = []
        #expect(await settle(attempts: 2_000) {
            screen.view.layoutIfNeeded()
            return screen.debugConfiguredIDs.contains("t1")
        }, "the held delivery never swapped in")
        // ⚠️ A SWAP, NOT A CHANGE (#756): animated, the pending row and its
        // delivered one cross-faded — the row and its avatar dimmed.
        #expect(screen.debugLastApplyAnimated == false, "the swap cross-faded")
        let landed = try #require(cell("Message p1", in: screen))
        #expect(!landed.isScalingOutSpinner, "the delivered row played the delivery twice")
        #expect(!landed.sendingSpinnerView.isAnimating)
        #expect(landed.row.alpha == 1)
    }

    /// While the message is on its way the spinner stands in its time's
    /// place (`You · ◌`), small; delivered, it scales out and the time takes
    /// the place back.
    @Test func theSpinnerStandsInTheTimesPlaceAndScalesOut() async throws {
        let pending = Self.message("p1", mine: true, minutes: 3, delivery: .sending)
        let (screen, driver, window) = makeScreen(phase: .content([pending]))
        defer { window.isHidden = true }
        let row = try #require(cell("Message p1", in: screen))
        row.layoutIfNeeded()
        let spinner = row.sendingSpinnerView
        #expect(spinner.isAnimating)
        #expect(row.isBouncingInSpinner, "the spinner did not bounce in")
        spinner.layer.removeAllAnimations()
        let header = row.row.headerTextLabel
        #expect(header.text == "You · ", "the time shows while the message is on its way: \(header.text ?? "-")")
        let headerFrame = header.convert(header.bounds, to: row.contentView)
        let prefixWidth = ("You · " as NSString).size(withAttributes: [.font: header.font as Any]).width
        let timeStart = headerFrame.minX + prefixWidth
        // The spinner is the ROW's (#920): measured in the same space as the line.
        let spinnerFrame = try #require(spinner.superview).convert(spinner.frame, to: row.contentView)
        #expect(abs(spinnerFrame.minX - timeStart) < 2, "the spinner is not where the time goes: \(spinnerFrame) vs \(timeStart)")
        #expect(abs(spinnerFrame.midY - headerFrame.midY) < 1, "\(spinnerFrame) vs \(headerFrame)")
        #expect(spinnerFrame.width < 14, "the spinner is a control's size, not the time's")

        driver.onPhaseChange?(.content([ConversationThreadMessage(
            id: "t1", senderID: ProfileID("me"), body: "Message p1", sentAt: pending.sentAt, isMine: true, quote: nil
        )]))
        screen.view.layoutIfNeeded()
        let delivered = try #require(cell("Message p1", in: screen))
        #expect(delivered.isScalingOutSpinner, "the spinner did not scale out on delivery")
        // ⚠️ The time waits for the loader to be gone — no crossfade (the
        // owner, 2026-10-17) — and the carried loader goes on turning rather
        // than replaying its entry.
        #expect(!delivered.isBouncingInTime, "the time came in over the leaving loader")
        #expect(delivered.row.headerTextLabel.text == "You · ", "the time shows while the loader leaves")
        #expect(await settle { !delivered.isScalingOutSpinner && !delivered.isBouncingInTime })
        let time = try #require(delivered.row.headerTextLabel.text)
        #expect(time.hasPrefix("You · ") && time.count > "You · ".count, "the time did not come back: \(time)")
    }

    /// ⚠️ A SEND THAT LANDS QUICKLY SHOWS NO LOADER (the owner, 2026-10-17):
    /// the loader waits `sendingLoaderDelay`; delivered within it, the time
    /// comes straight in and the loader never draws.
    @Test func aQuickSendShowsNoLoader() async throws {
        let pending = Self.message("p1", mine: true, minutes: 3, delivery: .sending)
        let (screen, driver, window) = makeScreen(phase: .content([pending]), loaderDelay: 0.4)
        defer { window.isHidden = true }
        let row = try #require(cell("Message p1", in: screen))
        #expect(!row.sendingSpinnerView.isAnimating, "the loader showed at once")
        #expect(row.sendingSpinnerView.alpha == 0)

        driver.onPhaseChange?(.content([ConversationThreadMessage(
            id: "t1", senderID: ProfileID("me"), body: "Message p1", sentAt: pending.sentAt, isMine: true, quote: nil
        )]))
        #expect(!row.isScalingOutSpinner, "a loader that never showed played its way out")
        #expect(await settle { !row.isBouncingInTime && row.row.headerTextLabel.text != "You · " })
        #expect(!row.sendingSpinnerView.isAnimating)
        // Well past the delay: the loader of a delivered send never comes.
        try await Task.sleep(for: .milliseconds(500))
        #expect(!row.sendingSpinnerView.isAnimating, "the loader showed after the send had landed")
    }

    /// A slow send shows the loader once the delay has passed.
    @Test func aSlowSendShowsTheLoaderAfterTheDelay() async throws {
        let pending = Self.message("p1", mine: true, minutes: 3, delivery: .sending)
        let (screen, _, window) = makeScreen(phase: .content([pending]), loaderDelay: 0.1)
        defer { window.isHidden = true }
        let row = try #require(cell("Message p1", in: screen))
        #expect(!row.sendingSpinnerView.isAnimating)
        #expect(await settle { row.sendingSpinnerView.isAnimating }, "the loader never came for a slow send")
    }

    /// ⚠️ A FAILED SEND NEVER TURNS ITS LOADER (#1640): offline, the send
    /// fails before the loader's delay — and the delayed start came anyway,
    /// a violet arc turning behind the red mark for good.
    @Test func aSendThatFailsBeforeTheDelayNeverShowsItsLoader() async throws {
        let pending = Self.message("p1", mine: true, minutes: 3, delivery: .sending)
        let (screen, driver, window) = makeScreen(phase: .content([pending]), loaderDelay: 0.1)
        defer { window.isHidden = true }
        let row = try #require(cell("Message p1", in: screen))
        driver.onPhaseChange?(.content([Self.message("p1", mine: true, minutes: 3, delivery: .failed)]))
        let failed = try #require(cell("Message p1", in: screen))
        #expect(failed.row.delivery == .failed, "precondition: the row failed")
        try await Task.sleep(for: .milliseconds(350))
        #expect(!row.sendingSpinnerView.isAnimating, "the loader turned on behind the failed mark")
        #expect(!failed.sendingSpinnerView.isAnimating, "the loader turned on behind the failed mark")
    }

    /// …and one that fails after its loader came: the loader goes, and stays
    /// gone.
    @Test func aSendThatFailsAfterTheDelayLosesItsLoader() async throws {
        let pending = Self.message("p1", mine: true, minutes: 3, delivery: .sending)
        let (screen, driver, window) = makeScreen(phase: .content([pending]), loaderDelay: 0.1)
        defer { window.isHidden = true }
        let row = try #require(cell("Message p1", in: screen))
        try #require(await settle { row.sendingSpinnerView.isAnimating }, "precondition: the loader came")
        driver.onPhaseChange?(.content([Self.message("p1", mine: true, minutes: 3, delivery: .failed)]))
        let failed = try #require(cell("Message p1", in: screen))
        #expect(!failed.sendingSpinnerView.isAnimating, "the loader stayed on a failed row")
        try await Task.sleep(for: .milliseconds(350))
        #expect(!failed.sendingSpinnerView.isAnimating, "the loader came back on a failed row")
    }

    // MARK: - Arrival and departure (#920)

    /// A message is the row's MESSAGE variant: no ♥, and the fade-up for its
    /// arrival and its departure.
    @Test func aMessageRowIsTheMessageVariant() throws {
        let (screen, _, window) = makeScreen(phase: .content([Self.message("m1", mine: false, minutes: 1)]))
        defer { window.isHidden = true }
        let row = try #require(cell("Message m1", in: screen))
        #expect(row.row.variant == .message)
        #expect(row.row.effect == .fadeUp)
        let like = try #require(Self.firstView(UIButton.self, in: row.row) { $0.accessibilityLabel == "Like comment" })
        #expect(like.isHidden, "a message wears a ♥")
    }

    /// Deleting plays the message's departure — it sinks back the way it rose
    /// — and the delete lands once the row is gone, not before.
    @Test func aDeletedMessageLeavesWithItsDepartureThenDeletes() async throws {
        let (screen, driver, window) = makeScreen(phase: .content([Self.message("m1", mine: true, minutes: 1)]))
        defer { window.isHidden = true }
        let row = try #require(cell("Message m1", in: screen))
        screen.deleteWithDeparture("m1")
        #expect(driver.deleted.isEmpty, "the delete landed before the departure played")
        let end = ThreadRowEffect.fadeUp.disappearEnd
        #expect(row.contentView.alpha == end.alpha)
        #expect(row.contentView.transform == end.transform, "\(row.contentView.transform)")
        #expect(await settle { driver.deleted == ["m1"] }, "the delete never landed")
    }

    private static func firstView<T: UIView>(_ type: T.Type, in view: UIView, where match: (T) -> Bool) -> T? {
        if let typed = view as? T, match(typed) { return typed }
        for subview in view.subviews {
            if let found = firstView(type, in: subview, where: match) { return found }
        }
        return nil
    }

    // MARK: - The correspondent's @handle (#752)

    /// The pill wears the @handle under the name once it is known, as a
    /// vertical post's author pill does; nothing under it before.
    @Test func thePeerPillShowsTheHandleUnderTheName() {
        let (screen, driver, window) = makeScreen(phase: .content([Self.message("m1", mine: false, minutes: 1)]))
        defer { window.isHidden = true }
        driver.onPeerChange?(ConversationThreadPerson(id: ProfileID("them"), name: "Ava Moreau", avatarURL: nil))
        window.layoutIfNeeded()
        #expect(screen.debugPeerPillLines == ["Ava Moreau"], "\(screen.debugPeerPillLines)")
        driver.onPeerChange?(ConversationThreadPerson(
            id: ProfileID("them"), name: "Ava Moreau", avatarURL: nil, handle: "ava.moreau"
        ))
        window.layoutIfNeeded()
        #expect(screen.debugPeerPillLines == ["Ava Moreau", "@ava.moreau"], "\(screen.debugPeerPillLines)")
    }

    /// Where the viewer stands with them, and the follows asked for.
    private final class Graph: SocialGraphReading, SocialGraphWriting, @unchecked Sendable {
        var relation: FollowRelation
        var refuses = false
        /// How long a read takes — a read still out when a follow lands.
        var readDelay: Duration = .zero
        /// Holds every read until `releaseReads()`: a test that must see the
        /// screen at rest BEFORE the relation lands asks for it on demand,
        /// rather than racing a wall-clock delay (#996).
        var holdsReads: Bool {
            get { heldLock.withLock { readsAreHeld } }
            set { heldLock.withLock { readsAreHeld = newValue } }
        }
        private var readsAreHeld = false
        private var heldReads: [CheckedContinuation<Void, Never>] = []
        private let heldLock = NSLock()
        private(set) var follows: [ProfileID] = []
        init(_ relation: FollowRelation) { self.relation = relation }
        func followRelation(to profileID: ProfileID) async throws -> FollowRelation {
            let answer = relation
            // ⚠️ ASKED AND PARKED UNDER ONE LOCK. The screen reads twice (the
            // person landing, then its appearance) and keeps the newest answer:
            // in two steps, a release between them left the second read parked
            // after everyone was let go, and it never answered.
            await withCheckedContinuation { continuation in
                let isHeld = heldLock.withLock {
                    if readsAreHeld { heldReads.append(continuation) }
                    return readsAreHeld
                }
                if !isHeld { continuation.resume() }
            }
            if readDelay > .zero { try? await Task.sleep(for: readDelay) }
            return answer
        }
        /// Whether a read is waiting on `releaseReads()`.
        var hasHeldRead: Bool { heldLock.withLock { !heldReads.isEmpty } }
        func releaseReads() {
            let released = heldLock.withLock {
                readsAreHeld = false
                defer { heldReads = [] }
                return heldReads
            }
            released.forEach { $0.resume() }
        }
        func setFollowing(_ following: Bool, for profileID: ProfileID) async throws {
            if refuses { throw CancellationError() }
            if following { follows.append(profileID) }
        }
        /// A private correspondent: a follow only asks (#968).
        var asks = false
        func follow(_ profileID: ProfileID) async throws -> FollowOutcome {
            try await setFollowing(true, for: profileID)
            guard asks else { return .following }
            relation = .requested
            return .requested
        }
    }

    private func makeScreen(
        graph: Graph, entities: EntityStore? = nil
    ) -> (ConversationThreadViewController, Driver, UIWindow) {
        let driver = Driver(initial: .content([Self.message("m1", mine: false, minutes: 1)]), muted: false)
        let screen = ConversationThreadViewController(
            driver: driver, mode: .full, prefill: "",
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            presence: SectionPresenceStore(scope: StorageScope()),
            voicePlayed: VoicePlayedStore(scope: StorageScope()),
            socialGraph: graph, followRelations: graph, entities: entities
        )
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = UINavigationController(rootViewController: screen)
        window.isHidden = false
        screen.view.layoutIfNeeded()
        return (screen, driver, window)
    }

    /// KNOWN FIRST (#2049, the owner 2026-11-02): a relation the app
    /// already holds — the inbox row that opened the thread read it — is on
    /// the pill at once, before the read; the read then confirms it.
    @Test func thePillStartsFromTheKnownRelation() async {
        let graph = Graph(.mutual)
        graph.holdsReads = true
        let entities = EntityStore()
        entities.setRelation(.mutual, for: ProfileID("them"))
        let (screen, driver, window) = makeScreen(graph: graph, entities: entities)
        defer { window.isHidden = true; graph.releaseReads() }
        driver.onPeerChange?(ConversationThreadPerson(id: ProfileID("them"), name: "Ava", avatarURL: nil))
        #expect(screen.debugPeerContextLine == .friends, "the pill waited for the read")
    }

    /// KNOWN FIRST, WHOLE (#2049, the owner's device 2026-11-02): the
    /// @handle the inbox taught the app is on the pill from its first frame —
    /// no line filling in under the push — and the pill is laid out before
    /// the bar takes it.
    @Test func thePillComesInWhole() async {
        let graph = Graph(.following)
        let entities = EntityStore()
        entities.upsert(AuthorSummary(id: ProfileID("them"), handle: "ava.moreau", displayName: "Ava Moreau", avatarURL: nil))
        let (screen, driver, window) = makeScreen(graph: graph, entities: entities)
        defer { window.isHidden = true }
        driver.onPeerChange?(ConversationThreadPerson(id: ProfileID("them"), name: "Ava Moreau", avatarURL: nil))
        window.layoutIfNeeded()
        #expect(screen.debugPeerPillLines == ["Ava Moreau", "@ava.moreau"], "\(screen.debugPeerPillLines)")
    }

    /// Laid out at its own size, outside any animation: what a push takes
    /// already has its face and lines in place.
    @Test func aSettledPillHasItsLayout() {
        let pill = SnapAuthorIdentityView()
        pill.setPerson(
            id: ProfileID("them"), name: "Ava Moreau", meta: "@ava.moreau", avatarURL: nil,
            pipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()), animated: false
        )
        pill.settleLayout()
        #expect(pill.bounds.width > 0 && pill.bounds.height > 0)
        #expect(pill.debugContentFrame == pill.bounds, "the content is not laid out at the pill's size")
    }

    /// ONE STATE PER PERSON (#2049): a follow made elsewhere — a profile
    /// card over the thread moves the app's store through the follow
    /// channel — reaches the pill: "Follows you", then "Friends", then
    /// "Follows you" again (#3041).
    @Test func thePillFollowsTheAppsOneCopy() async {
        let graph = Graph(.followedBy)
        let entities = EntityStore()
        let (screen, driver, window) = makeScreen(graph: graph, entities: entities)
        defer { window.isHidden = true }
        driver.onPeerChange?(ConversationThreadPerson(id: ProfileID("them"), name: "Ava", avatarURL: nil))
        #expect(await settle { entities.relation(to: ProfileID("them")) == .followedBy }, "the read was not written to the store")
        #expect(await settle { screen.debugPeerContextLine == .followsYou })
        entities.applyFollowChange(FollowChange(profileID: ProfileID("them"), isFollowing: true))
        #expect(await settle { screen.debugPeerContextLine == .friends }, "a follow back made elsewhere left the pill behind")
        entities.applyFollowChange(FollowChange(profileID: ProfileID("them"), isFollowing: false))
        #expect(await settle { screen.debugPeerContextLine == .followsYou })
    }

    /// THE PILL'S LINE IS PASSIVE (#2419, #3041): the handle while the read
    /// is under way, "Follows you" once it lands — and the pill follows
    /// nobody: no follow from a conversation.
    @Test func thePeerPillsLineIsPassive() async {
        let graph = Graph(.followedBy)
        graph.holdsReads = true
        let (screen, driver, window) = makeScreen(graph: graph)
        defer { window.isHidden = true; graph.releaseReads() }
        driver.onPeerChange?(ConversationThreadPerson(id: ProfileID("them"), name: "Ava", avatarURL: nil, handle: "ava"))
        #expect(await settle { graph.hasHeldRead })
        #expect(screen.debugPeerContextLine == .handle, "a relation before the read answered")
        #expect(screen.debugPeerPillLines == ["Ava", "@ava"], "\(screen.debugPeerPillLines)")
        graph.releaseReads()
        #expect(await settle { screen.debugPeerContextLine == .followsYou })
        window.layoutIfNeeded()
        #expect(screen.debugPeerPillLines == ["Ava", "Follows you"], "\(screen.debugPeerPillLines)")
        #expect(screen.debugPeerPillLabel == "Ava, follows you")
        #expect(graph.follows.isEmpty)
    }

    /// #3035'S LINE UNDER THE CORRESPONDENT'S NAME (#3041): a friend reads
    /// "👥 Friends" and no mark after the name; a follower "Follows you";
    /// anyone else, or a relation not known, "@handle". VoiceOver reads the
    /// name, then the line.
    @Test(arguments: [
        (FollowRelation?.some(.mutual), "Friends", "Ava Moreau, friend"),
        (.followedBy, "Follows you", "Ava Moreau, follows you"),
        (.following, "@ava.moreau", "Ava Moreau, @ava.moreau"),
        (.notFollowing, "@ava.moreau", "Ava Moreau, @ava.moreau"),
        (nil, "@ava.moreau", "Ava Moreau, @ava.moreau"),
    ])
    func thePeerPillSaysWhoTheyAreToTheViewer(_ relation: FollowRelation?, _ line: String, _ spoken: String) async throws {
        let entities = EntityStore()
        if let relation { entities.setRelation(relation, for: ProfileID("them")) }
        // Not known: the read is held, so nothing lands before the check.
        let graph = Graph(.mutual)
        graph.holdsReads = relation == nil
        if let relation { graph.relation = relation }
        let (screen, driver, window) = makeScreen(graph: graph, entities: entities)
        defer { window.isHidden = true; graph.releaseReads() }
        driver.onPeerChange?(ConversationThreadPerson(
            id: ProfileID("them"), name: "Ava Moreau", avatarURL: nil, handle: "ava.moreau"
        ))
        window.layoutIfNeeded()
        #expect(screen.debugPeerPillLines == ["Ava Moreau", line], "\(screen.debugPeerPillLines)")
        #expect(screen.debugPeerPillLabel == spoken)
        let pill = try #require(peerPill(screen))
        #expect(!pill.debugNameLabel.debugShowsGlyph, "the friends mark is still after the name")
        #expect(pill.debugContextLine.debugShowsGlyph == (relation == .mutual))
    }

    // MARK: - The pill is drawn once (#889)

    private func peerPill(_ screen: ConversationThreadViewController) -> SnapAuthorIdentityView? {
        screen.debugBarItems.first?.customView as? SnapAuthorIdentityView
    }

    /// A person beside content (#2145, #2594): a tap on the correspondent's
    /// pill pushes their profile, the header's one way to it — no card.
    @Test func aTapOnThePeerPillOpensTheirProfile() async throws {
        let (screen, driver, window) = makeScreen(phase: .content([Self.message("m1", mine: false, minutes: 1)]))
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        let pill = try #require(peerPill(screen))
        pill.debugTap()
        #expect(driver.identityTaps == 1, "the pill's tap did not open the profile")
    }

    /// ⚠️ A LATE RELATION CROSS-FADES THE LINE, IN PLACE (#889, #3041): the
    /// read answers after the pill is on screen, and the bar keeps its
    /// items, the item its pill — and the whole pill is never blurred out
    /// and back in for it.
    @Test func aLateRelationChangesTheGlyphInPlace() async throws {
        let graph = Graph(.mutual)
        graph.holdsReads = true
        let (screen, driver, window) = makeScreen(graph: graph)
        defer { window.isHidden = true }
        // Their @handle on show: the line the relation cross-fades from.
        driver.onPeerChange?(ConversationThreadPerson(id: ProfileID("them"), name: "Ava", avatarURL: nil, handle: "ava"))
        window.layoutIfNeeded()
        let items = screen.debugBarItems
        let pill = try #require(peerPill(screen))
        #expect(pill.window != nil, "the pill is not on screen: nothing to prove")
        #expect(pill.bounds.width > 0)
        #expect(screen.debugPeerContextLine == .handle, "the relation was already there")

        // ⚠️ AT REST FIRST (#996). The screen's first appearance can redraw
        // the whole pill on its own (the person landing); on a starved runner
        // that redraw was still running when a timed read answered, and the
        // flag below could not tell it from one the relation caused. The read
        // is held until the pill is still, then released.
        #expect(await settle { graph.hasHeldRead && !pill.isRedrawingWholePill })
        // Then time held for the layers: on a starved runner the line's fade
        // was over before the test looked (#3172).
        window.layer.speed = 0
        graph.releaseReads()
        #expect(await settle { screen.debugPeerContextLine == .friends })
        #expect(!pill.isRedrawingWholePill, "the whole pill was redrawn for the relation")
        #expect(pill.debugContextLine.debugIsCrossFading, "the late relation cut in")
        #expect(pill.debugContextLine.debugShowsGlyph, "the friends glyph is not on the line")
        #expect(!pill.debugNameLabel.debugShowsGlyph, "the friends mark is after the name")
        let after = screen.debugBarItems
        #expect(after.count == items.count)
        #expect(zip(after, items).allSatisfy { $0 === $1 }, "the bar's items were rebuilt")
        #expect(after.first?.customView === pill, "the pill was replaced")
    }

    /// ⚠️ THE SAME PERSON IS DRAWN ONCE (#889): their face and @handle land
    /// after their name, and change the pill in place; only someone else
    /// cross-fades the whole pill.
    @Test func aLateHandleForTheSamePersonChangesThePillInPlace() async throws {
        let (screen, driver, window) = makeScreen(phase: .content([Self.message("m1", mine: false, minutes: 1)]))
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        let pill = try #require(peerPill(screen))
        #expect(await settle { !pill.isRedrawingWholePill })

        driver.onPeerChange?(ConversationThreadPerson(
            id: ProfileID("them"), name: "Ava", avatarURL: URL(string: "https://example.test/ava.jpg"),
            handle: "ava.moreau"
        ))
        #expect(!pill.isRedrawingWholePill, "the whole pill cross-faded for its own handle")
        window.layoutIfNeeded()
        #expect(screen.debugPeerPillLines == ["Ava", "@ava.moreau"], "\(screen.debugPeerPillLines)")
        #expect(peerPill(screen) === pill)

        driver.onPeerChange?(ConversationThreadPerson(id: ProfileID("other"), name: "Ben", avatarURL: nil))
        #expect(pill.isRedrawingWholePill, "someone else was swapped in without the cross-fade")
    }

    /// The rule is the post pill's own: one mapping for both — friends
    /// only (#2603).
    @Test func theRelationMapsAsOnAPost() {
        typealias Mark = PersonRelationMark
        #expect(Mark(.notFollowing) == .none)
        #expect(Mark(.followedBy) == .none)
        #expect(Mark(.following) == .none)
        #expect(Mark(.mutual) == .friends)
        #expect(Mark(.viewer) == .none)
        #expect(Mark(.blocked) == .none)
        #expect(Mark(.requested) == .none)
    }
}
