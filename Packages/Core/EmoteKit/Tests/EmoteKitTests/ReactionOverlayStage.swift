import DesignSystem
import Foundation
@testable import MediaCore
@testable import MediaUI
import UIKit
@testable import EmoteKit

/// A window with a page under the reaction rail: a caption, a row of actions
/// with its ♥ and a text field's bar, the row low (the library opens up) or
/// high (it opens down). Taken down by `close`.
///
/// ⚠️ A package's test host never completes a presentation: the rail stands in the
/// window itself (`ReactionPlainBubble`), at the frames the popover is given.
@MainActor
final class ReactionOverlayStage {
    /// Where the ♥'s row stands: over the bar, or under a short text.
    enum Page: CaseIterable, Sendable {
        case low, high

        var rowMinY: CGFloat { self == .low ? 780 : 200 }
        /// The sign of a travel toward the library.
        var opening: CGFloat { self == .low ? -1 : 1 }
    }

    /// Art resident for every emote the panel can show, so tiles present at
    /// once and nothing bakes (tiny frames: the same art for each).
    static let engine: EmoteEngine = {
        let engine = EmoteEngine(diskCache: nil)
        let art = EmoteStripTests.sheetArt(frames: 2, step: 0.1)
        for emote in engine.catalog.all {
            engine.insert(art, for: emote, pixelSide: EmoteTileView.pixelSide, motion: .loop)
            engine.insert(art, for: emote, pixelSide: EmoteTileView.pixelSide, motion: .still)
        }
        return engine
    }()

    /// The post's reactions: counted, then two without, the second the
    /// viewer's.
    static func reactions(_ count: Int) -> [ReactionRailItem] {
        EmoteCatalog.shared.all.filter(\.isUnicodeEmoji).prefix(count).enumerated().map { index, emote in
            ReactionRailItem(emote: emote, count: index < count - 2 ? 900 - 40 * index : nil, isMine: index == 1)
        }
    }

    static func scratchRecents() -> EmoteRecents {
        let (defaults, suite) = scratchDefaults()
        return EmoteRecents(defaults: defaults, key: suite)
    }

    static func scratchHeights() -> EmoteKeyboardHeight { EmoteKeyboardHeight(defaults: scratchDefaults().defaults) }

    private static func scratchDefaults() -> (defaults: UserDefaults, suite: String) {
        let suite = "reaction-overlay-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        return (defaults, suite)
    }

    static let room = CGRect(x: 0, y: 62, width: 440, height: 800)

    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 440, height: 956))
    let screen = UIViewController()
    let row: UIView
    /// What the rail covers, over the row.
    let caption: UIView
    /// The post's text, from over the rail to the row.
    let text: UIView
    /// How much of the page's own ♥ and count shows.
    private(set) var glyphShown: CGFloat = 1
    /// How much of the rest of the post's interface shows.
    private(set) var surroundings: CGFloat = 1
    let heart = UIView(frame: CGRect(x: 229, y: 0, width: 44, height: 40))
    let field = UIButton(frame: CGRect(x: 16, y: 870, width: 340, height: 44))
    let overlay: ReactionRailOverlay

    init(_ page: Page = .low, reducesMotion: Bool = false, engine: EmoteEngine = ReactionOverlayStage.engine) {
        ReactionRailOverlay.debugStandsInTheWindow = true
        window.rootViewController = screen
        window.isHidden = false
        screen.view.frame = window.bounds
        row = UIView(frame: CGRect(x: 16, y: page.rowMinY, width: 408, height: 40))
        caption = UIView(frame: CGRect(x: 16, y: page.rowMinY - 48, width: 300, height: 40))
        text = UIView(frame: CGRect(x: 16, y: page.rowMinY - 120, width: 408, height: 112))
        row.addSubview(heart)
        [text, caption, row, field].forEach(screen.view.addSubview)
        overlay = ReactionRailOverlay(engine: engine, recents: Self.scratchRecents())
        overlay.showsExpandButton = true
        overlay.heights = Self.scratchHeights()
        overlay.reducesMotion = { reducesMotion }
    }

    /// The ♥ held: the rail opened on its row, at rest when `settled`.
    func open(
        _ items: [ReactionRailItem] = reactions(8), settled: Bool = true, finger: UIGestureRecognizer? = nil
    ) {
        let source = ReactionRailOverlay.Source(
            view: heart, finger: finger, row: row.convert(row.bounds, to: nil), room: Self.room,
            yielding: [caption], covered: text,
            dimming: { [weak self] in self?.surroundings = $0 },
            heart: .init(
                in: heart, rect: { CGRect(x: 10, y: 8, width: 24, height: 24) },
                show: { [weak self] in self?.glyphShown = $0 }
            )
        )
        overlay.present(items, from: source, in: window)
        if settled { overlay.debugSettle() }
    }

    func close() {
        overlay.dismiss(animated: false)
        overlay.debugSettle()
        window.rootViewController = nil
        window.subviews.forEach { $0.removeFromSuperview() }
        window.isHidden = true
    }

    /// `view` where it stands in the window.
    func frame(of view: UIView) -> CGRect { view.convert(view.bounds, to: nil) }
    var railFrame: CGRect { frame(of: overlay.rail) }
    var arrowFrame: CGRect { frame(of: overlay.debugArrow) }

    /// `point` of the window as the overlay's own recognisers read it.
    func inBubble(_ point: CGPoint) -> CGPoint { overlay.host.convert(point, from: nil) }

    /// The emotes' squares on the rail, in the window's space.
    var railEmotes: [CGRect] {
        overlay.rail.items.indices.map { overlay.rail.convert(overlay.rail.debugEmoteFrame($0), to: window) }
    }

    /// The library's first row's, by item; nil off the screen.
    func panelEmote(_ item: Int) -> CGRect? {
        let cell = overlay.debugPanel?.collectionView.cellForItem(at: IndexPath(item: item, section: 0))
        return (cell as? ReactionPanelCell).map { $0.slot.tile.convert($0.slot.tile.bounds, to: window) }
    }

    func hit(_ x: CGFloat, _ y: CGFloat) -> UIView? { window.hitTest(CGPoint(x: x, y: y), with: nil) }
}

/// A press's recogniser, its finger held where a test says, lifted when it
/// says.
@MainActor
final class HeldFinger: UIGestureRecognizer {
    var y: CGFloat
    var isDown = true

    init(y: CGFloat) {
        self.y = y
        super.init(target: nil, action: nil)
    }

    /// Down and moving until lifted, whatever UIKit sets.
    override var state: UIGestureRecognizer.State {
        get { isDown ? .changed : .ended }
        set { _ = newValue }
    }

    override func location(in view: UIView?) -> CGPoint { CGPoint(x: 100, y: y) }
}
