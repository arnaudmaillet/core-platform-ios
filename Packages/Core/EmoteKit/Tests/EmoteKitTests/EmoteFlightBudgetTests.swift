import DesignSystem
import Foundation
import MediaCore
import MediaUI
import Testing
import UIKit
@testable import EmoteKit

/// A hero flying a post's WORDS (#2986): its live content's emotes play
/// through the flight (`FlightActivity.letPlayThrough`), and the three places
/// the post is drawn — the row it leaves, the flight's twin, the page it
/// lands on — hold the budget's slots ONCE between them: the row is hidden
/// while the twin flies, the page until it lands.
///
/// ⚠️ PER WINDOW, AND RELEASED IN EVERY TEST, as `EmoteLabelFlightTests`
/// keeps its flights: a flight begun here stills nothing in another suite's
/// windows, and it never ends by itself (`maximumHold: .infinity`).
@MainActor
@Suite(.serialized, .sharesMainThread)
struct EmoteFlightBudgetTests {
    private let font = UIFont.systemFont(ofSize: 17)
    private let text = "hot 🔥 take :lol:"

    private static func art(side: Int) -> AnimatedIconArt {
        let frames = 12
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: side * frames, height: side), format: format)
            .image { context in
                UIColor.systemPink.setFill()
                context.fill(CGRect(x: 0, y: 0, width: side * frames, height: side))
            }
        return .sheet(AnimatedIconSheet(sheet: image, frameCount: frames, columns: frames, frameDuration: 1.0 / 30))
    }

    /// Every bucket of the text's emotes resident: a layout installs at once.
    private func warmEngine() throws -> EmoteEngine {
        let engine = EmoteEngine(diskCache: nil, animationProvider: { _ in nil })
        let motion: EmoteEngine.Motion = EmoteMotion.policy == .still ? .still : .loop
        for id in ["noto:1f525", "lol"] {
            let emote = try #require(engine.catalog.emote(id: id))
            for side in EmoteEngine.pixelBuckets {
                engine.insert(Self.art(side: side), for: emote, pixelSide: side, motion: motion)
            }
        }
        return engine
    }

    /// One of the post's three places: a label in its own container.
    private func place(in window: UIWindow, y: CGFloat, engine: EmoteEngine, shown: Bool) -> (UIView, EmoteLabel) {
        let container = UIView(frame: CGRect(x: 0, y: y, width: 400, height: 60))
        container.alpha = shown ? 1 : 0
        window.addSubview(container)
        let label = EmoteLabel(frame: CGRect(x: 10, y: 10, width: 320, height: 40))
        label.engine = engine
        label.font = font
        label.setEmoteText(text)
        container.addSubview(label)
        return (container, label)
    }

    private func players(of label: EmoteLabel) -> [AnimatedIconView] {
        label.artViews.compactMap { $0 as? AnimatedIconView }
    }

    private func makeWindow() -> UIWindow {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 400))
        window.isHidden = false
        return window
    }

    /// ⚠️ ONE EMOTE, ONE SLOT: the row hidden under its twin, the twin
    /// flying, the page hidden behind it — the twin's emotes play, and they
    /// are the only ones the engine counts.
    @Test func theFlightTheSourceAndThePageHoldEachEmoteOnce() throws {
        // Reduce Motion (and serious thermal pressure): stills, no slots.
        guard EmoteMotion.policy != .still else { return }
        let engine = try warmEngine()
        let window = makeWindow()
        defer { window.isHidden = true }
        let flight = FlightActivity.begin(in: window, maximumHold: .infinity)
        defer { flight.release() }
        let (_, row) = place(in: window, y: 0, engine: engine, shown: false)
        let (twinRoot, twin) = place(in: window, y: 100, engine: engine, shown: true)
        let (pageRoot, page) = place(in: window, y: 200, engine: engine, shown: false)
        FlightActivity.letPlayThrough(twinRoot)
        FlightActivity.letPlayThrough(pageRoot)
        [row, twin, page].forEach { $0.layoutIfNeeded() }
        try #require(FlightActivity.isActive(for: row), "the flight ended before the test released it")

        #expect(engine.animatedCount == 2, "slots held: \(engine.animatedCount) for two emotes on screen")
        #expect(row.showingEmoteCount == 0 && page.showingEmoteCount == 0, "a hidden place held a slot")
        #expect(players(of: twin).count == 2)
        #expect(players(of: twin).allSatisfy { !$0.isPaused }, "the twin's emotes sat the flight out")

        // The landing: the twin goes, the page shows — and takes the slots.
        twinRoot.alpha = 0
        pageRoot.alpha = 1
        EmoteLabel.recheckVisibility()
        page.layoutIfNeeded()
        #expect(engine.animatedCount == 2, "slots held at the landing: \(engine.animatedCount)")
        #expect(players(of: page).count == 2 && players(of: page).allSatisfy { !$0.isPaused },
                "the page's emotes arrived held, a restart at the landing")
    }

    /// More emotes than free slots: the overflow holds a still, as anywhere,
    /// and the budget is never passed.
    @Test func aTwinWithMoreEmotesThanSlotsStaysWithinTheBudget() throws {
        guard EmoteMotion.policy != .still else { return }
        let engine = try warmEngine()
        engine.maxAnimatedEmotes = 1
        let window = makeWindow()
        defer { window.isHidden = true }
        let flight = FlightActivity.begin(in: window, maximumHold: .infinity)
        defer { flight.release() }
        let (twinRoot, twin) = place(in: window, y: 100, engine: engine, shown: true)
        FlightActivity.letPlayThrough(twinRoot)
        twin.layoutIfNeeded()
        #expect(engine.animatedCount == 1, "the flight passed the budget: \(engine.animatedCount)")
        #expect(twin.posterEmoteCount == 1, "the overflow was not held still")
    }

    /// The control: a label that is not the flight's content still sits the
    /// flight out (#922), and a play-through root is let go when the flight
    /// lands.
    @Test func whatIsNotTheFlightsContentSitsItOut() throws {
        let engine = try warmEngine()
        let window = makeWindow()
        defer { window.isHidden = true }
        let flight = FlightActivity.begin(in: window, maximumHold: .infinity)
        let (other, label) = place(in: window, y: 0, engine: engine, shown: true)
        let (root, _) = place(in: window, y: 100, engine: engine, shown: true)
        FlightActivity.letPlayThrough(root)
        label.layoutIfNeeded()
        #expect(players(of: label).allSatisfy { $0.isPaused }, "an emote outside the content played through")
        #expect(!FlightActivity.isActive(for: root) && FlightActivity.isActive(for: other))
        flight.release()
        let next = FlightActivity.begin(in: window, maximumHold: .infinity)
        defer { next.release() }
        #expect(FlightActivity.isActive(for: root), "a root played through the next flight too")
    }
}
