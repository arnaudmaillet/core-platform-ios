#if DEBUG
import CoreNavigation
import DebugDashboard
import DesignSystem
import Instrumentation
import LaunchArguments
import UIKit

/// The swipe contract, on screen (#2843, design doc 0018): the table of the
/// screen on show, slot by slot, and the last drag a gate answered for, with
/// its winner and the level that decided.
///
/// Off by default: debug dashboard › Interface › Swipe table, or
/// `-swipe-overlay`.
///
/// ⚠️ "LAST" IS THE LAST DRAG A GATE OF THE CONTRACT WAS ASKED ABOUT: UIKit's
/// two pops, the tab switch, the drawer's close, a screen's stages. A list
/// that scrolls, a pager that pages or a close still outside the contract
/// (the full-screen post's) asks nobody, and leaves the line as it was.
public final class SwipeOverlay {
    private var window: OverlayWindow?
    private var timer: Timer?

    /// Adds the switch to the dashboard, and turns it on for
    /// `-swipe-overlay`. The tool owns the overlay.
    static func registerTool() {
        let overlay = SwipeOverlay()
        DebugTools.register(DebugTool(
            id: "swipe-overlay",
            title: "Swipe table",
            detail: "The screen's slots, the last drag's winner and its level (#2843)",
            cost: "the screen's table read 4 times a second",
            costMs: 0.1,
            isOn: { overlay.isOn },
            apply: { overlay.setOn($0) }
        ))
        if LaunchArgument.swipeOverlay.isPassed() { overlay.setOn(true) }
    }

    var isOn: Bool { timer != nil }

    func setOn(_ on: Bool) {
        guard on != isOn else { return }
        SwipeTrace.isRecording = on
        guard on else {
            timer?.invalidate()
            timer = nil
            window?.isHidden = true
            window = nil
            return
        }
        // Common modes: the line changes while a finger is down.
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        refresh()
    }

    private func refresh() {
        guard let main = DebugWindows.main, let scene = main.windowScene, let root = main.rootViewController else { return }
        let overlay = window ?? OverlayWindow(windowScene: scene)
        window = overlay
        overlay.show(SwipeOverlayText(screen: SwipeOverlayScreen.shown(from: root), last: SwipeTrace.lastDrag))
    }

    /// Passthrough, above the bars' items as the other overlays are.
    private final class OverlayWindow: AppWindow, DebugOverlayWindow {
        private let title = OverlayWindow.label(.bold)
        private let last = OverlayWindow.label(.regular)
        private let cells = SwipeOverlayText.order.map { _ in OverlayWindow.label(.semibold) }
        private let panel = UIStackView()
        private var shown: SwipeOverlayText?

        override init(windowScene: UIWindowScene) {
            super.init(windowScene: windowScene)
            windowLevel = .alert + 8
            isUserInteractionEnabled = false
            backgroundColor = .clear
            panel.axis = .vertical
            panel.spacing = 3
            panel.backgroundColor = UIColor.black.withAlphaComponent(0.75)
            panel.layer.cornerRadius = 8
            panel.isLayoutMarginsRelativeArrangement = true
            panel.layoutMargins = UIEdgeInsets(top: 6, left: 8, bottom: 6, right: 8)
            panel.addArrangedSubview(title)
            for row in stride(from: 0, to: cells.count, by: 3) {
                let line = UIStackView(arrangedSubviews: Array(cells[row..<min(row + 3, cells.count)]))
                line.distribution = .fillEqually
                line.spacing = 6
                line.alignment = .top
                panel.addArrangedSubview(line)
            }
            panel.addArrangedSubview(last)
            addSubview(panel)
            panel.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                panel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
                panel.widthAnchor.constraint(equalToConstant: min(bounds.width - 20, 340)),
                // Clear of the tab bar, and of the frame-rate line under it.
                panel.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor, constant: -130),
            ])
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        private static func label(_ weight: UIFont.Weight) -> UILabel {
            let label = UILabel()
            label.font = .monospacedSystemFont(ofSize: 10, weight: weight)
            label.textColor = .white
            label.numberOfLines = 2
            return label
        }

        func show(_ text: SwipeOverlayText) {
            guard text != shown || isHidden else { return }
            shown = text
            title.text = text.title
            last.text = text.last
            for (cell, line) in zip(cells, text.cells) { cell.text = line }
            isHidden = false
        }
    }
}

/// The screen on show, where it stands and the table it declares.
struct SwipeOverlayScreen {
    let name: String
    let place: SwipeContext.Place
    /// Nil: the screen declares none yet.
    let table: SwipeTable?

    /// The screen a drag would reach, from a window's root: what is presented
    /// over it, then the open drawer, the selected tab, the stack's top, and
    /// the first child on screen that declares a table.
    static func shown(from root: UIViewController) -> SwipeOverlayScreen {
        var screen = root
        var place = SwipeContext.Place.tabRoot
        while let presented = screen.presentedViewController, !presented.isBeingDismissed {
            screen = presented
            place = .presented
        }
        return shown(in: screen, place: place)
    }

    private static func shown(in screen: UIViewController, place: SwipeContext.Place) -> SwipeOverlayScreen {
        if let drawer = screen as? SideDrawerContainerViewController {
            return drawer.isOpen
                ? shown(in: drawer.drawerViewController, place: .drawer)
                : shown(in: drawer.mainViewController, place: place)
        }
        if let tabs = screen as? UITabBarController, let selected = tabs.selectedViewController {
            return shown(in: selected, place: .tabRoot)
        }
        if let stack = screen as? UINavigationController, let top = stack.topViewController {
            return shown(in: top, place: stack.viewControllers.count > 1 ? .pushed : place)
        }
        if let declaring = screen as? any SwipeDeclaring {
            let bounds = screen.viewIfLoaded?.bounds ?? .zero
            let table = declaring.swipeTable(at: CGPoint(x: bounds.midX, y: bounds.midY))
            return SwipeOverlayScreen(name: String(describing: type(of: screen)), place: place, table: table)
        }
        for child in screen.children where child.viewIfLoaded?.window != nil {
            let found = shown(in: child, place: place)
            let isContainer = child is UINavigationController || child is UITabBarController
                || child is SideDrawerContainerViewController
            if found.table != nil || isContainer { return found }
        }
        return SwipeOverlayScreen(name: String(describing: type(of: screen)), place: place, table: nil)
    }
}

/// The overlay's words. Pure, for tests.
struct SwipeOverlayText: Equatable {
    /// The grid, row by row: the three slots of →'s side, ↑ and ↓ between.
    static let order: [SwipeSlot] = [
        .fromLeadingEdge, .upward, .fromTrailingEdge,
        .rightward, .downward, .leftward,
    ]

    let title: String
    let cells: [String]
    let last: String

    init(screen: SwipeOverlayScreen, last drag: SwipeTrace.Drag?) {
        title = "\(screen.name) · \(screen.place)" + (screen.table == nil ? " · no table yet" : "")
        cells = Self.order.map { slot in
            let answer = screen.table?[slot] ?? .passThrough
            // F1: the table is not read there.
            let isBack = slot == .fromLeadingEdge && screen.place == .pushed
            return "\(Self.arrow(slot)) \(isBack ? "back (rule)" : Self.words(answer))"
        }
        guard let drag else {
            last = "last drag: none yet"
            return
        }
        let winner = Self.words(drag.resolution.winner)
        last = "last \(Self.arrow(drag.slot)) \(winner) · \(drag.resolution.level) · \(drag.gate)"
    }

    static func arrow(_ slot: SwipeSlot) -> String {
        switch slot {
        case .fromLeadingEdge: "|→"
        case .fromTrailingEdge: "←|"
        case .leftward: "←"
        case .rightward: "→"
        case .upward: "↑"
        case .downward: "↓"
        }
    }

    static func words(_ answer: SwipeAnswer) -> String {
        switch answer {
        case .passThrough: "–"
        case .action(let action): words(action.kind)
        case .block(let reason): "✕ \(reason)"
        }
    }

    static func words(_ winner: SwipeResolution.Winner) -> String {
        switch winner {
        case .content: "content"
        case .action(let kind): words(kind)
        case .block(let reason): "✕ \(reason)"
        case .rubberBand: "rubber band"
        }
    }

    static func words(_ kind: SwipeAction.Kind) -> String {
        switch kind {
        case .back: "back"
        case .close: "close"
        case .switchTab(.previous): "tab before"
        case .switchTab(.next): "tab after"
        case .page(.previous): "page before"
        case .page(.next): "page after"
        case .refresh: "refresh"
        case .openPanel: "open panel"
        case .closePanel: "close panel"
        case .push: "push"
        }
    }
}
#endif
