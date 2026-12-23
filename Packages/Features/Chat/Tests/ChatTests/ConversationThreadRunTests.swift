import CoreModels
import CoreStorage
import DesignSystem
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import Chat
@testable import ThreadKit

/// A conversation's runs on screen (#3029): one face and one `Name · hour`
/// per run, the messages under it at the text's leading edge, each still
/// spoken in full and headed by its full date when pressed — and the runs
/// re-grouped, with no jump, when a message lands, its head goes, or older
/// history comes in above.
@MainActor
struct ConversationThreadRunTests {
    private final class Driver: ConversationThreadDriving {
        var onPhaseChange: ((ConversationThreadPhase) -> Void)?
        var onPeerChange: ((ConversationThreadPerson) -> Void)?
        var onViewerChange: ((ConversationThreadPerson) -> Void)?
        var onReplyStateChange: ((ConversationThreadReplyDraft?) -> Void)?
        var onActionNotice: ((String, String) -> Void)?
        var onPinnedChange: ((Bool?) -> Void)?
        var onLoadingOlderChange: ((Bool) -> Void)?

        let initial: [ConversationThreadMessage]

        init(initial: [ConversationThreadMessage]) { self.initial = initial }

        func viewDidLoad() {
            onPeerChange?(ConversationThreadPerson(id: ConversationThreadRunTests.sofia, name: "Sofía Reyes", avatarURL: nil))
            onPhaseChange?(.content(initial))
        }
        func push(_ messages: [ConversationThreadMessage]) { onPhaseChange?(.content(messages)) }
        func refresh() {}
        func send(_ text: String) {}
        func beginReply(to messageID: String) {}
        func cancelReply() {}
        func forward(_ messageID: String) {}
        func delete(_ messageID: String) {}
        func didTapIdentity() {}
        func togglePinned() {}
    }

    fileprivate static let sofia = ProfileID("sofia")
    /// A fixed afternoon, days back: one day, whatever the hour the suite runs.
    private static let afternoon = Calendar.current.date(byAdding: .day, value: -3, to: Calendar.current.startOfDay(for: Date()))!
        .addingTimeInterval(17 * 3_600)

    private static func message(_ id: String, minute: Double, mine: Bool = false) -> ConversationThreadMessage {
        ConversationThreadMessage(
            id: id, senderID: mine ? ProfileID("me") : sofia, body: "Message \(id)",
            sentAt: afternoon.addingTimeInterval(minute * 60), isMine: mine, quote: nil
        )
    }

    /// Sofía's run of three, then the viewer's answer.
    private static let short = [
        message("s1", minute: 18), message("s2", minute: 19), message("s3", minute: 20), message("me1", minute: 31, mine: true),
    ]

    private func makeScreen(_ messages: [ConversationThreadMessage]) -> (ConversationThreadViewController, Driver, UIWindow) {
        let driver = Driver(initial: messages)
        let screen = ConversationThreadViewController(
            driver: driver, mode: .full, prefill: "", imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            presence: SectionPresenceStore(scope: StorageScope()),
            voicePlayed: VoicePlayedStore(scope: StorageScope())
        )
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = UINavigationController(rootViewController: screen)
        window.isHidden = false
        // Not the system keyboard (see `ConversationThreadViewControllerTests.makeScreen`).
        _ = ComposerProbes.fakeKeyboard(in: screen.view, for: screen.debugComposeBar, top: window.bounds.height + 100)
        screen.view.layoutIfNeeded()
        return (screen, driver, window)
    }

    private func settle(looks: Int = 6_000, _ condition: () -> Bool) async -> Bool {
        for _ in 0..<looks {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }

    private func bodyFrame(of id: String, in screen: ConversationThreadViewController) -> CGRect? {
        guard let label = screen.debugRow(of: id)?.row.bodyTextLabel else { return nil }
        return label.convert(label.bounds, to: nil)
    }

    @Test func aRunDrawsOneHeaderAndItsMessagesKeepTheTextsLeadingEdge() async throws {
        let (screen, _, window) = makeScreen(Self.short)
        defer { window.isHidden = true }
        #expect(await settle { screen.debugRow(of: "me1") != nil })
        #expect(screen.debugRunPosition(of: "s1") == .first)
        #expect(screen.debugRunPosition(of: "s3") == .last)
        #expect(screen.debugRunPosition(of: "me1") == .alone)
        let head = try #require(screen.debugRow(of: "s1"))
        let inside = try #require(screen.debugRow(of: "s2"))
        #expect(head.row.drawsRunHeader && !inside.row.drawsRunHeader)
        #expect(screen.debugRow(of: "me1")?.row.drawsRunHeader == true, "the viewer's answer opens a run of its own")
        let headBody = try #require(bodyFrame(of: "s1", in: screen))
        let insideBody = try #require(bodyFrame(of: "s2", in: screen))
        #expect(abs(insideBody.minX - headBody.minX) < 0.5, "the column stays straight")
        // Tight under the message above: the run's gap, not the one between runs.
        #expect(insideBody.minY - headBody.maxY < ThreadRowCell.rowSpacing)
    }

    /// Grouping is visual only: VoiceOver hears name and hour on every
    /// message, and the long press heads each with its full date (#3028).
    @Test func everyMessageOfARunKeepsItsNameHourAndFullDate() async throws {
        let (screen, _, window) = makeScreen(Self.short)
        defer { window.isHidden = true }
        #expect(await settle { screen.debugRow(of: "s3") != nil })
        let inside = try #require(screen.debugRow(of: "s3"))
        let hour = TimeText.string(Self.short[2].sentAt, as: .clock)
        #expect(inside.spokenRunHeader == "Sofía Reyes · \(hour)")
        #expect(screen.debugMenuHeading(for: "s3") == TimeText.string(Self.short[2].sentAt, as: .fullDateTime))
        #expect(screen.debugMenuTitles(for: "s3").contains("Reply"), "the long press works inside a run")
    }

    /// A message that continues the last run lands with no header; the one
    /// above it closes up to the run's gap.
    @Test func aMessageThatContinuesTheRunLandsWithoutAHeader() async throws {
        let (screen, driver, window) = makeScreen(Self.short)
        defer { window.isHidden = true }
        #expect(await settle { screen.debugRow(of: "me1") != nil })
        driver.push(Self.short + [Self.message("me2", minute: 32, mine: true)])
        #expect(await settle { screen.debugRow(of: "me2") != nil })
        #expect(screen.debugRunPosition(of: "me1") == .first)
        #expect(screen.debugRunPosition(of: "me2") == .last)
        #expect(screen.debugRow(of: "me1")?.runPosition == .first, "the row above takes its new place")
        #expect(screen.debugRow(of: "me2")?.row.drawsRunHeader == false)
        // Re-measured, not only re-styled: the gap above the new message is the run's.
        #expect(await settle {
            screen.view.layoutIfNeeded()
            guard let above = bodyFrame(of: "me1", in: screen), let below = bodyFrame(of: "me2", in: screen) else { return false }
            return below.minY - above.maxY < ThreadRowCell.rowSpacing
        }, "the row above kept the gap between runs")
    }

    /// Deleting or unsending the run's head: the next message takes the face
    /// and the name line.
    @Test func deletingTheHeadPromotesTheNextMessage() async throws {
        let (screen, driver, window) = makeScreen(Self.short)
        defer { window.isHidden = true }
        #expect(await settle { screen.debugRow(of: "s2") != nil })
        #expect(screen.debugRow(of: "s2")?.row.drawsRunHeader == false)
        driver.push(Self.short.filter { $0.id != "s1" })
        #expect(await settle { screen.debugRow(of: "s2")?.row.drawsRunHeader == true })
        #expect(screen.debugRunPosition(of: "s2") == .first)
        #expect(screen.debugRunPosition(of: "s3") == .last)
    }

    /// Older history lands above (#600): the first message on screen becomes
    /// the continuation of an older run and loses its name line — and its
    /// words stay exactly where the reader was reading them.
    @Test func olderHistoryRegroupsWithNoJumpInTheContent() async throws {
        let long = (0..<60).map { Self.message("m\($0)", minute: 120 + Double($0), mine: $0 % 6 == 5) }
        let (screen, driver, window) = makeScreen(long)
        defer { window.isHidden = true }
        let stream = screen.collectionView
        #expect(await settle { screen.hasRenderedContent && stream.contentSize.height > stream.bounds.height })
        // The reader scrolls back to the oldest message.
        screen.scrollViewWillBeginDragging(stream)
        #expect(await settle { !screen.debugHoldsTail })
        screen.debugScroll(to: -stream.adjustedContentInset.top, userScroll: true)
        stream.layoutIfNeeded()
        #expect(await settle { screen.debugRow(of: "m0") != nil })
        #expect(screen.debugRow(of: "m0")?.row.drawsRunHeader == true)
        let before = try #require(bodyFrame(of: "m0", in: screen))

        // Sofía wrote a minute before: m0 now continues her older run.
        driver.push([Self.message("older", minute: 119)] + long)
        #expect(await settle { screen.debugRunPosition(of: "m0") == .middle })
        stream.layoutIfNeeded()
        #expect(screen.debugRow(of: "m0")?.row.drawsRunHeader == false)
        let after = try #require(bodyFrame(of: "m0", in: screen))
        #expect(abs(after.minY - before.minY) < 0.5, "the words moved \(after.minY - before.minY) pt")
    }
}
