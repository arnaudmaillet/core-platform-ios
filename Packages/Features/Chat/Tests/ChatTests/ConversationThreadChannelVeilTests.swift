import CoreModels
import CoreStorage
import DesignSystem
import MediaCore
import MediaCoreFixtures
import Testing
import Transitions
import UIKit
@testable import Chat

/// A channel opened from its showcase (#3053): placeholder messages, only
/// their content blurred, and the centred card where joining waits for an
/// admin, the history readable everywhere else, the bottom bar the way in —
/// and the veil leaving in place once the viewer is let in.
@MainActor
struct ConversationThreadChannelVeilTests {
    private typealias Driver = ConversationThreadDriver
    private typealias Bar = ConversationReaderBar

    private static let pitch = ChannelPitch(
        authorName: "Leo Marchetti", authorAvatarURL: nil, text: "Ask to join and I'll let you in."
    )

    private func identity(
        _ state: ConversationViewerState, _ visibility: ConversationVisibility = .listedOnRequest
    ) -> ConversationIdentity {
        ConversationIdentity(
            kind: .channel, name: "Film stock club", description: "Stocks, labs, and what came back.",
            visibility: visibility, subscriberCount: 50_000, viewerState: state
        )
    }

    // MARK: - The state table

    /// #3053's table, row by row: standing → history drawing, card, bottom.
    @Test func theStateTable() throws {
        // On request, never asked: placeholders, the card with the pitch,
        // Request to Join.
        let never = Driver.channel(identity: identity(.none), pitch: Self.pitch)
        #expect(never.readerStanding == .canRequest)
        #expect(never.readerStanding?.channelHistory == .placeholders)
        let neverCard = try #require(never.channelCard)
        #expect(neverCard.history == .placeholders)
        #expect(neverCard.subtitle == "50K subscribers")
        #expect(neverCard.body == .pitch(description: "Stocks, labs, and what came back.", pitch: Self.pitch))
        let neverBar = Bar.spec(for: .canRequest, card: neverCard)
        #expect(neverBar.primary?.title == "Request to Join" && !neverBar.primaryIsQuiet)

        // Requested: placeholders, the card's note, Requested (quiet).
        let asked = Driver.channel(identity: identity(.requested), pitch: Self.pitch)
        let askedCard = try #require(asked.channelCard)
        #expect(askedCard.history == .placeholders)
        #expect(askedCard.body == .requested)
        let askedBar = Bar.spec(for: .requested, card: askedCard)
        #expect(askedBar.primary?.title == "Requested" && askedBar.primaryIsQuiet)

        // Public, not in: readable, no card, Join.
        let open = Driver.channel(identity: identity(.none, .public))
        #expect(open.readerStanding == .canJoin && open.channelCard == nil)
        #expect(Bar.spec(for: .canJoin, card: nil).primary?.title == "Join Channel")

        // Subscriber: readable, no card, no bar.
        let subscriber = Driver.channel(identity: identity(.subscriber))
        #expect(subscriber.readerStanding == .subscribed && subscriber.channelCard == nil)
        #expect(Bar.spec(for: .subscribed, card: nil).isEmpty)

        // Its owner: readable, the composer.
        let owner = Driver.channel(identity: identity(.owner))
        #expect(owner.canPost && owner.channelCard == nil)

        // Banned: nothing drawn, the existing wording on the card, no bar.
        let banned = Driver.channel(identity: identity(.banned))
        let bannedCard = try #require(banned.channelCard)
        #expect(bannedCard.history == .none)
        #expect(bannedCard.body == .unavailable(ConversationChannelCard.bannedNote))
        #expect(Bar.spec(for: .unavailable, card: bannedCard).isEmpty, "the wording is the card's")
    }

    /// A showcase whose channel can't be shown keeps its card's words.
    @Test func aDeletedOrPrivateChannelSaysSoAsItsCardDid() throws {
        let deleted = ChannelEmbed(conversationID: ConversationID("ch-gone"), availability: .deleted)
        let gone = Driver.channel(identity: Driver.identity(of: deleted), availability: .deleted)
        #expect(gone.readerStanding == .unavailable)
        #expect(try #require(gone.channelCard).body == .unavailable("This channel no longer exists"))
        let turnedPrivate = Driver.channel(identity: identity(.none, .private))
        #expect(try #require(turnedPrivate.channelCard).body == .unavailable("This channel is private"))
    }

    /// Only a CHANNEL's history waits for an admin: a group's standings are
    /// drawn as they were (no card).
    @Test func noGroupWearsTheVeil() {
        var group = ConversationIdentity(kind: .group, name: "Hike", visibility: .public, viewerState: .none)
        #expect(Driver.group(identity: group, rowTitle: "Hike", faces: []).channelCard == nil)
        group = ConversationIdentity(kind: .group, name: "Hike", visibility: .listedOnRequest, viewerState: .none)
        #expect(Driver.group(identity: group, rowTitle: "Hike", faces: []).channelCard == nil)
    }

    // MARK: - Flown out of its marker (#3229)

    /// A pull down closes it only while it is veiled: a history that can be
    /// read scrolls under the finger.
    @Test func aPullDownClosesOnlyAVeiledChannel() throws {
        for (state, visibility, closes) in [
            (.requested, .listedOnRequest, true), (.none, .listedOnRequest, true), (.banned, .listedOnRequest, true),
            (.none, .public, false), (.subscriber, .listedOnRequest, false), (.owner, .public, false),
        ] as [(ConversationViewerState, ConversationVisibility, Bool)] {
            let (screen, _, window) = makeScreen(
                card: Driver.channel(identity: identity(state, visibility)),
                screen: ChannelFlownThreadViewController.self
            )
            defer { window.isHidden = true }
            let flown = try #require(screen as? ChannelFlownThreadViewController)
            #expect(flown.zoomVerticalDismissalPermitted(at: .zero, in: flown.view) == closes, "\(state) \(visibility)")
        }
    }

    /// It rides the flight as one block, its veil with it, and is itself again
    /// after: whole, under the finger, let in as any other.
    @Test func aFlownChannelRidesAndComesBack() throws {
        let (screen, driver, window) = makeScreen(
            card: Driver.channel(identity: identity(.requested)), screen: ChannelFlownThreadViewController.self
        )
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        let flown = try #require(screen as? ChannelFlownThreadViewController)
        try #require(flown.view.bounds.size == window.bounds.size)
        let veil = try #require(flown.debugChannelVeil)
        let resting = (veil: veil.frame, stream: flown.collectionView.frame)
        #expect(flown.zoomWordsGround() == flown.view.backgroundColor && flown.zoomWordsGround() != nil)
        #expect(!flown.setZoomWordsOpacity(0.5), "the thread rode before any flight")

        flown.setZoomDismissState(ZoomDismissState(
            progress: 0.5, card: CGRect(x: 60, y: 200, width: 200, height: 400), cornerRadius: 30, isSettling: false
        ))
        flown.setZoomContentHidden(true)
        #expect(flown.view.alpha == 1, "the page that flies was hidden")
        #expect(flown.setZoomWordsOpacity(0.5) && abs(flown.view.alpha - 0.5) < 0.001)
        flown.view.layoutIfNeeded()
        #expect(veil.frame == resting.veil && flown.collectionView.frame == resting.stream, "laid out again in flight")

        flown.zoomTransitionDidEnd()
        #expect(flown.view.alpha == 1 && flown.view.mask == nil)
        let touched = try #require(flown.view.hitTest(CGPoint(x: 195, y: 420), with: nil))
        #expect(touched.isDescendant(of: flown.view) && touched !== flown.view)
        // Let in: the veil leaves the stage it stands on.
        driver.change(to: Driver.channel(identity: identity(.subscriber)))
        #expect(flown.group?.channelCard == nil)
    }

    // MARK: - The placeholders

    /// The rows come from their index alone: their lines, their picture
    /// tile, their day and their time. There is no input for a message.
    @Test func thePlaceholderRowsComeFromTheirIndexAlone() {
        let rows = (0..<ChannelVeilPlaceholders.count).map { ChannelVeilPlaceholders.row($0) }
        let again = (0..<ChannelVeilPlaceholders.count).map { ChannelVeilPlaceholders.row($0) }
        #expect(rows == again, "the same every time")
        #expect(rows.contains { $0.hasMedia }, "no picture tile in the rhythm")
        #expect(rows.filter(\.opensDay).count == 3, "a pill where each day starts")
        for (row, next) in zip(rows, rows.dropFirst()) {
            #expect(next.daysAgo < row.daysAgo || (next.daysAgo == row.daysAgo && next.minute > row.minute),
                    "oldest first, newest at the bottom")
        }
        #expect(rows.last?.daysAgo == 1, "nothing written today: the times are fictitious, never in the future")
        #expect(rows.allSatisfy { $0.minute < 24 * 60 })
    }

    /// The thread sharp — the channel's face, each row's "name · time", the
    /// day pills — and only each message's content blurred: filler words,
    /// never a message's. VoiceOver reads none of it.
    @Test func thePlaceholdersAreTheThreadSharpTheirContentFiller() throws {
        let (screen, _, window) = makeScreen(card: Driver.channel(identity: identity(.none), pitch: Self.pitch))
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        let veil = try #require(screen.debugChannelVeil)
        #expect(veil.debugDrawsPlaceholders)
        let placeholders = veil.debugPlaceholders
        let headers = placeholders.debugLabelTexts.filter { $0.contains(" · ") }
        #expect(headers.count == ChannelVeilPlaceholders.count, "\(placeholders.debugLabelTexts)")
        #expect(headers.allSatisfy { $0.hasPrefix("Film stock club · ") }, "\(headers)")
        let others = placeholders.debugLabelTexts.filter { !$0.isEmpty && !$0.contains(" · ") }
        #expect(others.isEmpty, "a label past the headers: \(others)")
        #expect(placeholders.debugPillTitles.count == 3)
        let lines = placeholders.debugDrawnLines
        let words = lines.flatMap { $0.split(separator: " ").map(String.init) }
        #expect(lines.count == (0..<ChannelVeilPlaceholders.count).map { ChannelVeilPlaceholders.row($0).lines.count }
            .reduce(0, +))
        #expect(!words.isEmpty && words.allSatisfy { ChannelVeilPlaceholders.filler.contains($0) }, "\(words)")
        #expect(veil.debugPlaceholdersAreHidden, "VoiceOver reads the placeholders")
        #expect(screen.collectionView.accessibilityElementsHidden, "VoiceOver reads the stream under the card")
    }

    /// Two channels, the same content under their names: nothing of a
    /// channel but its name and face reaches its placeholders.
    @Test func thePlaceholdersContentIsNoChannels() throws {
        let other = ConversationIdentity(
            kind: .channel, name: "Print room", description: "Proofs, plates and the press.",
            visibility: .listedOnRequest, subscriberCount: 340, viewerState: .requested
        )
        var drawn: [[String]] = []
        for group in [Driver.channel(identity: identity(.none), pitch: Self.pitch), Driver.channel(identity: other)] {
            let (screen, _, window) = makeScreen(card: group)
            defer { window.isHidden = true }
            window.layoutIfNeeded()
            drawn.append(try #require(screen.debugChannelVeil).debugPlaceholders.debugDrawnLines)
        }
        #expect(drawn[0] == drawn[1] && !drawn[0].isEmpty)
    }

    // MARK: - The card

    @Test func theCardSaysWhatEachViewerIsTold() throws {
        let (screen, driver, window) = makeScreen(card: Driver.channel(identity: identity(.none), pitch: Self.pitch))
        defer { window.isHidden = true }
        let veil = try #require(screen.debugChannelVeil)
        #expect(veil.debugPitchLine == "Leo: Ask to join and I'll let you in.")
        #expect(veil.debugNote == nil)
        #expect(veil.debugCardAccessibilityLabel
            == "Channel Film stock club, 50K subscribers, Stocks, labs, and what came back., "
            + "Leo: Ask to join and I'll let you in.")
        #expect(screen.debugReaderStanding == .canRequest && screen.debugShowsReaderBar)

        driver.change(to: Driver.channel(identity: identity(.requested), pitch: Self.pitch))
        #expect(veil.debugPitchLine == nil)
        #expect(veil.debugNote == ConversationChannelCard.requestedNote)
        #expect(screen.debugShowsReaderBar)

        driver.change(to: Driver.channel(identity: identity(.banned)))
        #expect(veil.debugNote == ConversationChannelCard.bannedNote)
        #expect(!veil.debugDrawsPlaceholders, "a banned viewer's history stood for")
        #expect(!screen.debugShowsReaderBar, "the wording is the card's, not the bar's")
    }

    /// A description longer than a line wraps, rather than truncate on one.
    @Test func theWordsWrapAtTheCardsWidth() throws {
        let long = ConversationIdentity(
            kind: .channel, name: "Print room", description: "Proofs, plates and the press, from the studio floor.",
            visibility: .listedOnRequest, subscriberCount: 340, viewerState: .none
        )
        let (screen, _, window) = makeScreen(card: Driver.channel(identity: long, pitch: Self.pitch))
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        let veil = try #require(screen.debugChannelVeil)
        #expect(veil.debugDescriptionLines == 2, "\(veil.debugDescriptionFrame)")
    }

    /// Centred between the top bar and the bottom bar — on the smallest
    /// iPhone, with the type at the app's ceiling, too.
    @Test(arguments: [CGSize(width: 390, height: 844), CGSize(width: 375, height: 667)])
    func theCardIsCentredBetweenTheBars(size: CGSize) throws {
        for category in [UIContentSizeCategory.large, .accessibilityExtraExtraExtraLarge] {
            let (screen, _, window) = makeScreen(
                card: Driver.channel(identity: identity(.none), pitch: Self.pitch), size: size, category: category
            )
            defer { window.isHidden = true }
            window.layoutIfNeeded()
            let veil = try #require(screen.debugChannelVeil)
            let bar = try #require(screen.debugReaderBar)
            let card = veil.convert(veil.debugCardFrame, to: screen.view)
            let top = screen.view.safeAreaInsets.top
            let bottom = bar.convert(bar.bounds, to: screen.view).minY
            #expect(card.minY >= top, "\(category) \(size): the card under the top bar")
            #expect(card.maxY <= bottom, "\(category) \(size): the card under the bottom bar")
            #expect(card.minX >= 0 && card.maxX <= size.width)
            let room = (top + ConversationChannelVeilView.Metrics.margin + bottom
                - ConversationChannelVeilView.Metrics.margin) / 2
            if category == .large {
                #expect(abs(card.midY - room) < 1, "\(size): off centre by \(card.midY - room)")
            }
        }
    }

    // MARK: - Let in

    /// Accepted with the thread open: the veil leaves in place, the bar
    /// with it, and the stream is VoiceOver's again.
    @Test func letInTheVeilLeavesInPlace() throws {
        let (screen, driver, window) = makeScreen(card: Driver.channel(identity: identity(.requested)))
        defer { window.isHidden = true }
        #expect(screen.debugChannelVeil != nil)
        driver.change(to: Driver.channel(identity: identity(.subscriber)))
        #expect(screen.debugChannelVeil == nil, "the veil stayed")
        #expect(!screen.debugShowsReaderBar)
        #expect(!screen.collectionView.accessibilityElementsHidden)
        #expect(ConversationChannelVeilView.fadeDuration <= 0.3)
    }

    // MARK: - Fixtures

    private final class VeilDriver: ConversationThreadDriving {
        var onPhaseChange: ((ConversationThreadPhase) -> Void)?
        var onPeerChange: ((ConversationThreadPerson) -> Void)?
        var onViewerChange: ((ConversationThreadPerson) -> Void)?
        var onReplyStateChange: ((ConversationThreadReplyDraft?) -> Void)?
        var onActionNotice: ((String, String) -> Void)?
        var onPinnedChange: ((Bool?) -> Void)?
        var onLoadingOlderChange: ((Bool) -> Void)?
        var onGroupChange: ((ConversationThreadGroup?) -> Void)?
        var group: ConversationThreadGroup

        init(group: ConversationThreadGroup) { self.group = group }

        // A veiled thread reads nothing: no phase at all.
        func viewDidLoad() { onGroupChange?(group) }
        func refresh() {}
        func send(_ text: String) {}
        func beginReply(to messageID: String) {}
        func cancelReply() {}
        func forward(_ messageID: String) {}
        func delete(_ messageID: String) {}
        func didTapIdentity() {}
        func togglePinned() {}

        func change(to next: ConversationThreadGroup) {
            group = next
            onGroupChange?(next)
        }
    }

    private func makeScreen(
        card group: ConversationThreadGroup, size: CGSize = CGSize(width: 390, height: 844),
        category: UIContentSizeCategory = .large,
        screen type: ConversationThreadViewController.Type = ConversationThreadViewController.self
    ) -> (ConversationThreadViewController, VeilDriver, UIWindow) {
        let driver = VeilDriver(group: group)
        let screen = type.init(
            driver: driver, mode: .full, prefill: "", imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            presence: SectionPresenceStore(scope: StorageScope()),
            voicePlayed: VoicePlayedStore(scope: StorageScope())
        )
        let window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.traitOverrides.preferredContentSizeCategory = category
        window.rootViewController = UINavigationController(rootViewController: screen)
        window.isHidden = false
        screen.view.layoutIfNeeded()
        return (screen, driver, window)
    }
}
