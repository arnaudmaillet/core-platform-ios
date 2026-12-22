import LaunchArguments
import UIKit

/// Whether the app vibrates (Settings → App and Device → Playback and Sound
/// → Haptics, #470). On by default. iOS's own System Haptics setting still
/// applies underneath: off there, nothing vibrates whatever this says.
public enum HapticPreference {
    static let key = "sound.haptics"
    /// Swappable for tests.
    nonisolated(unsafe) static var defaults: UserDefaults = .standard

    public static var isOn: Bool {
        get { defaults.object(forKey: key) as? Bool ?? true }
        set { defaults.set(newValue, forKey: key) }
    }
}

// The app's ONLY feedback generators, PRIVATE to this file (#1884): the
// player (`Haptics`) is their one user. Each wraps UIKit's and adds the one
// check: nothing fires, and nothing warms, while Haptics is off.
//
// ⚠️ A ROLE, NEVER A STYLE. A call site names the moment (`Haptics.play`),
// never a generator or a style. `HapticsTests` fails if a UIKit feedback
// generator or one of these names appears outside this file: a switch
// honoured by 40 call sites and ignored by the 41st is a broken switch, and
// a style named at a call site is a feel tuned in two places.

/// `UIImpactFeedbackGenerator`, behind the Haptics switch.
@MainActor
private final class HapticImpact {
    private let generator: UIImpactFeedbackGenerator

    init(style: UIImpactFeedbackGenerator.FeedbackStyle = .medium) {
        generator = UIImpactFeedbackGenerator(style: style)
    }

    func prepare() {
        guard HapticPreference.isOn else { return }
        generator.prepare()
    }

    func impactOccurred() {
        guard HapticPreference.isOn else { return }
        generator.impactOccurred()
    }

    func impactOccurred(intensity: CGFloat) {
        guard HapticPreference.isOn else { return }
        generator.impactOccurred(intensity: intensity)
    }
}

/// `UISelectionFeedbackGenerator`, behind the Haptics switch.
@MainActor
private final class HapticSelection {
    private let generator = UISelectionFeedbackGenerator()

    init() {}

    func prepare() {
        guard HapticPreference.isOn else { return }
        generator.prepare()
    }

    func selectionChanged() {
        guard HapticPreference.isOn else { return }
        generator.selectionChanged()
    }
}

/// `UINotificationFeedbackGenerator`, behind the Haptics switch.
@MainActor
private final class HapticNotification {
    private let generator = UINotificationFeedbackGenerator()

    init() {}

    func prepare() {
        guard HapticPreference.isOn else { return }
        generator.prepare()
    }

    func notificationOccurred(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        guard HapticPreference.isOn else { return }
        generator.notificationOccurred(type)
    }
}

// MARK: - The haptic map (#1881)

/// THE APP'S HAPTIC VOCABULARY (#1881): a call site names the ROLE a moment
/// plays — `Haptics.play(.held)` — never a generator or a style. One table
/// (`recipe`) gives each role its generator, style and intensity, and it is
/// the only place the feel is tuned: the same moment feels the same on
/// every screen.
///
/// The rules every role keeps (Apple HIG "Playing haptics", WWDC19/21):
/// - **causality** — it answers what the viewer's finger did, at that
///   moment; never a background event, a sync, an error they did not cause;
/// - **rarely, lightly** — never on every tap, a navigation push or pop, a
///   list's scroll or its rubber band, a plain button;
/// - **never doubling the system** — context menus, `UISwitch`,
///   `UIDatePicker`, `UIPickerView` and the system slider play their own;
/// - **never the only channel** — the app reads whole with haptics off.
///
/// Silent on purpose (the owner's decisions, 2026-10-29): turning a state
/// OFF (unfollow, unlike, unbookmark, a boost's undo), tab taps and pager
/// settles, sending a message or a comment, transport controls, map taps.
/// One exception (the owner, 2026-12-11, #2830): a SWIPE between two main
/// screens (`TabSwitchTransition`) plays `step` the moment it decides to
/// land — the whole space changes without the viewer looking at the tab
/// bar. A tab tap and every inner pager's settle stay silent. Another (the
/// owner, 2026-12-22, #3084): a like taken back by a second tap, under
/// `-reaction-toggle`, plays `takeBack`, the lightest role.
public enum Haptic: Sendable, CaseIterable {
    /// A fine step under the finger: a ruler notch, the dial, the timeline,
    /// a choice in a list or a picker row.
    case tick
    /// A coarse step under the finger: a page crossed on a scrub, an emote
    /// crossing the wheel's detent, a shelf settling on a new item.
    case step
    /// A custom long press is recognised (never a context menu: it plays the
    /// system's own).
    case held
    /// A drag crosses its commit point with the finger still down — a pull,
    /// the trash, the capture lock. Once per crossing, silent on disarm.
    case armed
    /// A custom drag lifts an item: the tray, the timeline.
    case grab
    /// That item lands in a new place.
    case drop
    /// A scrub, a ruler or a dial reaches its end or its centre.
    case boundary
    /// A state the viewer adds turns on, on the control itself: follow,
    /// repost, bookmark, a comment's like. Turning it off is silent.
    case toggleOn
    /// A like the viewer gave, taken back by their next tap (#3084, under
    /// `-reaction-toggle`): the lightest role, lighter than `tick`.
    case takeBack
    /// A weighty action fires: a stake or a boost, the shutter, recording
    /// starting or stopping.
    case commit
    /// The outcome of the viewer's own action — through `Feedback`'s toasts
    /// or beside a visible message, never twice.
    case success
    case warning
    case error

    /// THE ONE TABLE: what each role plays. Each starts at today's dominant
    /// choice for its moment (#1882), so moving a call site onto a role
    /// changes the feel only where the app was inconsistent.
    public var recipe: HapticRecipe {
        switch self {
        case .tick: .selection
        // The page bar's (the owner, on a device, 2026-10-25: selection too
        // faint, medium too strong).
        case .step: .impact(.light, intensity: 1)
        case .held: .impact(.medium, intensity: 1)
        // `PullThresholdFeedback`'s.
        case .armed: .selection
        case .grab: .impact(.light, intensity: 1)
        case .drop: .impact(.soft, intensity: 1)
        case .boundary: .impact(.rigid, intensity: 0.5)
        // `Feedback.toggled`'s.
        case .toggleOn: .impact(.light, intensity: 1)
        // A soft impact at low intensity: below the selection's click.
        case .takeBack: .impact(.soft, intensity: 0.4)
        case .commit: .impact(.medium, intensity: 1)
        case .success: .notification(.success)
        case .warning: .notification(.warning)
        case .error: .notification(.error)
        }
    }

    /// A step under the finger: paced (`Haptics.stepSpacing`).
    var isStep: Bool { self == .tick || self == .step }
}

/// What a role plays: one of UIKit's three feedback generators, and its
/// style or type.
public enum HapticRecipe: Hashable, Sendable {
    case selection
    case impact(UIImpactFeedbackGenerator.FeedbackStyle, intensity: CGFloat)
    case notification(UINotificationFeedbackGenerator.FeedbackType)
}

/// THE PLAYER (#1882): `play` a role, `prepare` it ahead of the moment.
///
/// - **Warm generators.** One long-lived generator per recipe, built on
///   first use and kept, and prepared again right after each play so a
///   burst stays warm — `prepare()` only helps AHEAD of the moment, which is
///   why a host calls `prepare(_:)` when its gesture starts (touch-down,
///   `.began`, a pull's first point). A generator built in the handler is
///   cold and lands late.
/// - **The switch.** Nothing plays and nothing warms while Haptics is off
///   (`HapticPreference`); the system switch sits underneath, with no
///   public API to read it.
/// - **Paced.** `tick` and `step` never play twice within `stepSpacing`
///   (leading edge, the extra dropped, never queued: iOS rate-limits fast
///   feedback at 32 Hz and the actuator rings 20–50 ms after a pulse); any
///   other role played twice within `repeatSpacing` plays once.
@MainActor
public enum Haptics {
    /// Between two `tick`s or two `step`s, at least.
    public static let stepSpacing: TimeInterval = 0.060
    /// Between two plays of the same role, at least.
    public static let repeatSpacing: TimeInterval = 0.100

    /// Plays `role`, unless the switch is off or it is too soon.
    public static func play(_ role: Haptic) {
        guard HapticPreference.isOn else { return }
        #if DEBUG
        let now = recorder?.clock?() ?? clock()
        #else
        let now = clock()
        #endif
        #if DEBUG
        // Recorded instead of played, with its own pacing: a test asserts on
        // it with no device, and no other test's haptics.
        if let recorder {
            if let last = recorder.lastPlayed[role], now - last < spacing(of: role) { return }
            recorder.lastPlayed[role] = now
            recorder.record(role, sound: recorder.overrides?[role] ?? .recipe(role.recipe))
            return
        }
        #endif
        if let last = lastPlayed[role], now - last < spacing(of: role) { return }
        lastPlayed[role] = now
        #if DEBUG
        if logs { print("haptic \(role)") }
        // A candidate the playground gave this role (#2193 § 4), after the
        // switch and the pacing, as the role itself would.
        if let candidate = HapticOverrides.shared[role] {
            audition(candidate)
            return
        }
        #endif
        let recipe = role.recipe
        switch recipe {
        case .selection:
            let generator = selection
            generator.selectionChanged()
            generator.prepare()
        case .impact(let style, let intensity):
            let generator = impact(style)
            generator.impactOccurred(intensity: intensity)
            generator.prepare()
        case .notification(let type):
            notification.notificationOccurred(type)
            notification.prepare()
        }
    }

    /// Warms `role`'s generator for a moment about to come. Nothing while the
    /// switch is off.
    public static func prepare(_ role: Haptic) {
        guard HapticPreference.isOn else { return }
        #if DEBUG
        if let recorder {
            recorder.recordPrepare(role)
            return
        }
        if let candidate = HapticOverrides.shared[role] {
            prepareAudition(candidate)
            return
        }
        #endif
        switch role.recipe {
        case .selection: selection.prepare()
        case .impact(let style, _): impact(style).prepare()
        case .notification: notification.prepare()
        }
    }

    private static var lastPlayed: [Haptic: TimeInterval] = [:]

    private static func spacing(of role: Haptic) -> TimeInterval {
        role.isStep ? stepSpacing : repeatSpacing
    }
    private static let selection = HapticSelection()
    private static let notification = HapticNotification()
    private static var impacts: [UIImpactFeedbackGenerator.FeedbackStyle: HapticImpact] = [:]

    private static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle) -> HapticImpact {
        if let generator = impacts[style] { return generator }
        let generator = HapticImpact(style: style)
        impacts[style] = generator
        return generator
    }

    /// The clock the pacing reads. Swappable for tests.
    static var clock: () -> TimeInterval = { CACurrentMediaTime() }

    #if DEBUG
    /// Records each role played, in order, after the switch and the pacing,
    /// while set — INSTEAD of playing it: what a test asserts on, with no
    /// device and no generator. ⚠️ TASK-LOCAL: suites run side by side, and a
    /// global recorder would hear another test's haptics.
    @TaskLocal public static var recorder: HapticRecorder?

    /// `-haptics-log`: a `haptic <role>` line per play — the simulator's QA
    /// hook (it has no Taptic Engine: a sim run can only check that the right
    /// role fired).
    static let logs = LaunchArgument.hapticsLog.isPassed()

    /// The playground's player (#2193): plays `sound` now, behind the switch
    /// but with no pacing — the playground's bursts set their own spacing.
    public static func audition(_ sound: HapticSound) {
        guard HapticPreference.isOn else { return }
        if let recorder {
            recorder.recordAudition(sound)
            return
        }
        switch sound {
        case .recipe(.selection):
            selection.selectionChanged()
            selection.prepare()
        case .recipe(.impact(let style, let intensity)):
            let generator = impact(style)
            generator.impactOccurred(intensity: intensity)
            generator.prepare()
        case .recipe(.notification(let type)):
            notification.notificationOccurred(type)
            notification.prepare()
        case .pattern(let pattern):
            HapticPatternPlayer.shared.play(pattern)
        case .systemVibration:
            HapticSystemVibration.play()
        }
    }

    /// Warms what `audition(sound)` will play.
    public static func prepareAudition(_ sound: HapticSound) {
        guard HapticPreference.isOn, recorder == nil else { return }
        switch sound {
        case .recipe(.selection): selection.prepare()
        case .recipe(.impact(let style, _)): impact(style).prepare()
        case .recipe(.notification): notification.prepare()
        case .pattern: HapticPatternPlayer.shared.prepare()
        case .systemVibration: break
        }
    }

    #endif
}

#if DEBUG
/// What `Haptics` played (and warmed), in order. Tests set one as
/// `Haptics.recorder`, act, and read `played`.
@MainActor
public final class HapticRecorder {
    public private(set) var played: [Haptic] = []
    public private(set) var prepared: [Haptic] = []
    /// What each play in `played` sounded like: the role's recipe, or the
    /// candidate `overrides` gives it.
    public private(set) var sounds: [HapticSound] = []
    /// What `Haptics.audition` played.
    public private(set) var auditioned: [HapticSound] = []
    /// The candidates this recorder's plays read, instead of the app's
    /// (`HapticOverrides.shared`): a test's own, beside other suites.
    public var overrides: HapticOverrides?
    /// The pacing, this recorder's own.
    var lastPlayed: [Haptic: TimeInterval] = [:]
    /// The clock its pacing reads, when a test drives time.
    public var clock: (() -> TimeInterval)?

    public init() {}

    func record(_ role: Haptic, sound: HapticSound) {
        played.append(role)
        sounds.append(sound)
    }
    func recordAudition(_ sound: HapticSound) { auditioned.append(sound) }
    func recordPrepare(_ role: Haptic) { prepared.append(role) }

    /// Runs `body` with a fresh recorder (and its own pacing) for this
    /// task; returns what played.
    public static func recording(_ body: () throws -> Void) rethrows -> [Haptic] {
        let recorder = HapticRecorder()
        try Haptics.$recorder.withValue(recorder) { try body() }
        return recorder.played
    }
}
#endif
