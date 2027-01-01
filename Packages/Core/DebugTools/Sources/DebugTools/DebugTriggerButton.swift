import CoreModels
import DebugDashboard
import DesignSystem
import Instrumentation
import LaunchArguments
import UIKit

#if DEBUG

/// What the debug button remembers across launches.
struct DebugTriggerMemory {
    enum Delay: Int, CaseIterable {
        case now = 0, threeSeconds = 3, tenSeconds = 10
        var title: String { self == .now ? "Now" : "\(rawValue) s" }
    }

    let defaults: UserDefaults

    /// The last choice, for Replay.
    var last: DebugDemo? {
        get { defaults.string(forKey: "debugTrigger.last").flatMap(DebugDemo.init) }
        nonmutating set { defaults.set(newValue?.rawValue, forKey: "debugTrigger.last") }
    }

    var delay: Delay {
        get { Delay(rawValue: defaults.integer(forKey: "debugTrigger.delay")) ?? .now }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "debugTrigger.delay") }
    }

    /// Where the button stands, as a share of the room it may take: the same
    /// place on another iPhone or turned round. The trailing edge, a third
    /// of the way down, until it is dragged.
    var place: CGPoint {
        get {
            guard let saved = defaults.array(forKey: "debugTrigger.place") as? [Double], saved.count == 2
            else { return CGPoint(x: 1, y: 0.35) }
            return CGPoint(x: saved[0], y: saved[1])
        }
        nonmutating set { defaults.set([Double(newValue.x), Double(newValue.y)], forKey: "debugTrigger.place") }
    }
}

/// The floating debug button (#3223): one small button over every screen,
/// whose native menu fires the app's toasts and notifications
/// (`DebugDemo`) on the screen under test.
///
/// - **The dashboard's switch** (`-trigger-button`) shows and hides it live.
///   Hidden, there is no window, no timer and no display link.
/// - **Its window is never the key one** (`PassThroughWindow`): the toasts
///   are drawn for the scene's key window only, and the keyboard would close.
/// - **At the app window's own level**, over it by order: under the toasts,
///   the dashboard and App Lock, and no "cover" for what counts the windows
///   above the app (`OutboxSurroundings`).
public final class DebugTriggerButton {
    public static let shared = DebugTriggerButton()

    private let memory: DebugTriggerMemory
    private let player: DebugDemoPlayer
    private let switchIsOn: @MainActor () -> Bool
    private let appWindow: @MainActor () -> UIWindow?
    private var tokens = NotificationTokens()
    private(set) var window: DebugTriggerWindow?

    init(
        defaults: UserDefaults = .standard,
        player: DebugDemoPlayer = .shared,
        switchIsOn: @escaping @MainActor () -> Bool = { DebugFlags.isOn("-trigger-button") },
        appWindow: @escaping @MainActor () -> UIWindow? = { DebugWindows.main }
    ) {
        memory = DebugTriggerMemory(defaults: defaults)
        self.player = player
        self.switchIsOn = switchIsOn
        self.appWindow = appWindow
    }

    /// Follows the switch from now on. The dashboard's switches are user
    /// defaults: any change may be it. A scene that comes up shows the button
    /// a launch left on.
    ///
    /// ⚠️ NEVER ON `queue: .main`: the defaults post this notification on the
    /// writer's thread, and a queued observer makes the writer WAIT for the
    /// main thread. `TeenProtections.record` writes its defaults under its
    /// lock off the main thread while the main thread waits for that lock
    /// (`WalletStore`): the app froze at launch, the map blank (#2932).
    /// Observed on the writer's thread, the hop to the main actor waits for
    /// nothing.
    public func followSwitch(in center: NotificationCenter = .default) {
        tokens = NotificationTokens(center: center)
        for name in [UserDefaults.didChangeNotification, UIScene.didActivateNotification] {
            tokens.add(center.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            })
        }
        refresh()
    }

    func refresh() {
        guard switchIsOn() else {
            window?.isHidden = true
            window = nil
            return
        }
        guard window == nil, let app = appWindow() else { return }
        window = DebugTriggerWindow(over: app, memory: memory) { [weak self] in self?.menu() ?? UIMenu() }
    }

    // MARK: - The menu

    /// Built at each opening: Replay names the last choice.
    func menu() -> UIMenu {
        let replay = UIAction(
            title: memory.last.map { "Replay: \($0.title)" } ?? "Replay",
            image: .symbol(named: "arrow.counterclockwise"),
            attributes: memory.last == nil ? .disabled : []
        ) { [weak self] _ in
            guard let self, let last = memory.last else { return }
            play(last)
        }
        let sections = DebugDemo.Section.allCases.map { section in
            UIMenu(
                title: section.rawValue,
                subtitle: section == .notifications ? "Local: the server's sending is not tested" : nil,
                image: .symbol(named: Self.symbol(of: section)),
                children: DebugDemo.allCases.filter { $0.section == section }.map { demo in
                    UIAction(title: demo.title) { [weak self] _ in self?.play(demo) }
                }
            )
        }
        let delay = UIMenu(
            title: "Delay", subtitle: memory.delay.title, image: AppSymbol.timer.image(), options: .singleSelection,
            children: DebugTriggerMemory.Delay.allCases.map { delay in
                UIAction(title: delay.title, state: delay == memory.delay ? .on : .off) { [weak self] _ in
                    self?.memory.delay = delay
                }
            }
        )
        return UIMenu(children: [UIMenu(options: .displayInline, children: [replay])] + sections + [
            UIMenu(options: .displayInline, children: [delay]),
        ])
    }

    private static func symbol(of section: DebugDemo.Section) -> String {
        switch section {
        case .toasts: "capsule"
        case .notifications: AppSymbol.bellBadge.rawValue
        case .hardCases: "exclamationmark.triangle"
        }
    }

    func play(_ demo: DebugDemo) {
        memory.last = demo
        player.play(demo, after: TimeInterval(memory.delay.rawValue))
    }
}

/// The button's window: a band under the status bar, as the toasts' own, so
/// it never takes the status bar's style over.
final class DebugTriggerWindow: PassThroughWindow, DebugOverlayWindow {
    static let side: CGFloat = 44
    static let margin: CGFloat = 8

    let button = UIButton(configuration: .glass())
    private weak var app: UIWindow?
    private let memory: DebugTriggerMemory
    private var tokens = NotificationTokens()
    /// The keyboard's top, on screen, while it is up.
    private var keyboardTop: CGFloat = .greatestFiniteMagnitude
    private var grab: CGPoint = .zero

    init(over app: UIWindow, memory: DebugTriggerMemory, menu: @escaping () -> UIMenu) {
        self.app = app
        self.memory = memory
        if let scene = app.windowScene { super.init(windowScene: scene) } else { super.init(frame: app.bounds) }
        windowLevel = .normal
        backgroundColor = .clear
        overrideUserInterfaceStyle = app.overrideUserInterfaceStyle
        let root = Root(appWindow: app)
        root.turned = { [weak self] in self?.fit() }
        root.view.backgroundColor = .clear
        rootViewController = root
        button.configuration?.cornerStyle = .capsule
        button.configuration?.image = .symbol(named: "ladybug")
        // A mark in a round button of one size, at every text size.
        button.maximumContentSizeCategory = .large
        button.accessibilityLabel = "Debug: toasts and notifications"
        button.accessibilityIdentifier = "debug.trigger"
        button.showsMenuAsPrimaryAction = true
        button.preferredMenuElementOrder = .fixed
        button.menu = UIMenu(children: [UIDeferredMenuElement.uncached { $0(menu().children) }])
        let drag = UIPanGestureRecognizer(target: self, action: #selector(dragged))
        button.addGestureRecognizer(drag)
        root.view.addSubview(button)
        followKeyboard()
        isHidden = false
        fit()
    }

    /// The button's centre may be anywhere in here, in the window's space.
    var room: CGRect {
        let safe = app?.safeAreaInsets ?? .zero
        let inset = Self.side / 2 + Self.margin
        let bottom = min(bounds.height - safe.bottom, keyboardTop - frame.minY)
        return CGRect(
            x: safe.left + inset, y: inset,
            width: max(0, bounds.width - safe.left - safe.right - 2 * inset),
            height: max(0, bottom - 2 * inset)
        )
    }

    /// The band, then the button at its place in it.
    func fit() {
        guard let app else { return }
        let top = max(app.safeAreaInsets.top, 0)
        frame = CGRect(
            x: app.frame.minX, y: app.frame.minY + top, width: app.bounds.width, height: app.bounds.height - top
        )
        rootViewController?.view.frame = bounds
        button.bounds.size = CGSize(width: Self.side, height: Self.side)
        place(memory.place)
    }

    private func place(_ share: CGPoint) {
        let room = room
        button.center = CGPoint(x: room.minX + room.width * share.x, y: room.minY + room.height * share.y)
    }

    /// Above the keyboard while it is up, back after.
    private func followKeyboard() {
        tokens.add(NotificationCenter.default.addObserver(
            forName: UIResponder.keyboardWillChangeFrameNotification, object: nil, queue: nil
        ) { [weak self] note in
            let end = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect)?.minY
            MainActor.assumeIsolated { self?.keyboardMoved(to: end ?? .greatestFiniteMagnitude) }
        })
    }

    func keyboardMoved(to top: CGFloat) {
        keyboardTop = top
        place(memory.place)
    }

    @objc private func dragged(_ drag: UIPanGestureRecognizer) {
        let at = drag.location(in: rootViewController?.view)
        switch drag.state {
        case .began:
            let from = drag.translation(in: rootViewController?.view)
            grab = CGPoint(x: button.center.x - at.x + from.x, y: button.center.y - at.y + from.y)
        case .changed:
            move(to: CGPoint(x: at.x + grab.x, y: at.y + grab.y))
        case .ended, .cancelled:
            remember()
        default:
            break
        }
    }

    /// Under the finger, inside its room.
    func move(to centre: CGPoint) {
        let room = room
        button.center = CGPoint(
            x: min(max(centre.x, room.minX), room.maxX), y: min(max(centre.y, room.minY), room.maxY)
        )
    }

    func remember() {
        let room = room
        guard room.width > 0, room.height > 0 else { return }
        memory.place = CGPoint(
            x: (button.center.x - room.minX) / room.width, y: (button.center.y - room.minY) / room.height
        )
    }

    private final class Root: PassThroughRootController {
        var turned: () -> Void = {}

        override func viewWillTransition(to size: CGSize, with coordinator: any UIViewControllerTransitionCoordinator) {
            super.viewWillTransition(to: size, with: coordinator)
            coordinator.animate(alongsideTransition: nil) { [weak self] _ in self?.turned() }
        }
    }
}
#endif
