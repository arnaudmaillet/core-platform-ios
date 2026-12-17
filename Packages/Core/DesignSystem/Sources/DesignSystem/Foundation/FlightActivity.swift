import UIKit

/// Whether a screen transition's flight is in the air in a WINDOW — a hero
/// zoom, its landing cover and hold, a grab dismissal, a text reveal — for
/// content that must not play through one.
///
/// ⚠️ ANIMATED EMOTES SIT OUT A FLIGHT (the owner, 2026-10-15): a flight lays
/// out its cards inside its own animation, and an emote placed then flew in
/// from the label's corner; copies of the caption on both ends drew it
/// twice. While any flight is up in its window an `EmoteLabel` draws plain
/// glyphs and the post page's shortcut wheel hides, and both come back when
/// the last one lands.
///
/// Per window, not process-wide: a flight only stills what it flies over,
/// and a test host's transition — often abandoned, or staged with no window
/// at all — never stills another suite's labels (#713/#716's trap). A flight
/// with no window stills nothing.
///
/// Counted, not a flag: a landing hold can overlap the next flight's staging.
/// The flights themselves begin and end it (CoreNavigation's
/// `FlightOrientationLock` and reveal transition); this package only carries
/// the state, which both sides can see.
@MainActor
public enum FlightActivity {
    /// Posted when a window's activity starts or ends; the object is the
    /// window.
    public static let didChangeNotification = Notification.Name("FlightActivity.didChange")

    /// The windows with a flight in the air, and how many. Held weakly: a
    /// window freed mid-flight drops out, and a new window at the same
    /// address is never mistaken for it.
    private final class Entry {
        weak var window: UIWindow?
        var count = 0
        init(window: UIWindow) { self.window = window }
    }

    private static var entries: [Entry] = []

    /// Whether a flight is in the air in `view`'s window — for `view`: a
    /// view inside a play-through root (`letPlayThrough`) answers no. Off a
    /// window, no.
    public static func isActive(for view: UIView) -> Bool {
        guard let window = view.window, isActive(in: window) else { return false }
        return !playsThrough(view)
    }

    private static func isActive(in window: UIWindow) -> Bool {
        entries.contains { $0.window === window && $0.count > 0 }
    }

    // MARK: - What plays through (#2986)

    /// ⚠️ A FLIGHT'S LIVE CONTENT PLAYS THROUGH IT (the owner, 2026-12-16,
    /// #2986): a hero that flies a post's WORDS carries a live view, laid out
    /// before take-off and never in the air, its source hidden and its
    /// landing behind it — so neither reason above holds, and its emotes keep
    /// moving, on the shared clock, at the phase the source showed. The roots
    /// are that content, the source it leaves (shown again at a close's
    /// landing) and the page it lands on (shown at an opening's): all three
    /// take over from one another on the same frame of the same clock.
    ///
    /// Held weakly, and only for the flights in the air: a root in a window
    /// with none is refused, and every root of a window is let go when its
    /// last flight lands (`ended`) — the next flight stills it again.
    private static let playThroughRoots = NSHashTable<UIView>.weakObjects()

    /// `root`'s subtree plays through the flights in the air in its window
    /// (a root with no window yet: the next one it joins), until they land.
    public static func letPlayThrough(_ root: UIView) {
        if let window = root.window, !isActive(in: window) { return }
        playThroughRoots.add(root)
    }

    /// Whether `view` is inside a play-through root.
    static func playsThrough(_ view: UIView) -> Bool {
        guard playThroughRoots.count > 0 else { return false }
        return sequence(first: view, next: { $0.superview }).contains { playThroughRoots.contains($0) }
    }

    /// One flight's hold: released when it lands, idempotently, and by
    /// itself after `maximumHold` — a transition UIKit abandons never reaches
    /// its completion, and a hold nothing released would still every emote
    /// for the rest of the session.
    @MainActor
    public final class Lease {
        private var isHeld = true
        private weak var window: UIWindow?
        fileprivate init(window: UIWindow?) { self.window = window }

        public func release() {
            guard isHeld else { return }
            isHeld = false
            if let window { FlightActivity.ended(in: window) }
        }
    }

    /// The longest a flight may hold: every one lands long before this.
    public static let maximumHold: TimeInterval = 10

    /// A flight took off in `window`; release the lease when it lands. No
    /// window: a lease that stills nothing.
    ///
    /// `maximumHold` is the self-release: the flights themselves keep the
    /// default. ⚠️ A TEST'S FLIGHT PASSES `.infinity` (#2590): it lasts
    /// until the test releases it. A wait counts looks, not time, and on a
    /// starved runner ten real seconds passed between `begin` and the art
    /// landing — the flight had ended by itself, and the label played.
    public static func begin(in window: UIWindow?, maximumHold: TimeInterval = FlightActivity.maximumHold) -> Lease {
        let lease = Lease(window: window)
        guard let window else { return lease }
        entries.removeAll { $0.window == nil }
        let entry = entries.first { $0.window === window } ?? {
            let entry = Entry(window: window)
            entries.append(entry)
            return entry
        }()
        entry.count += 1
        if entry.count == 1 { NotificationCenter.default.post(name: didChangeNotification, object: window) }
        // STRONG, as `FlightOrientationLock`'s: the timeout must still count
        // down a lease whose owner was freed without releasing it.
        if maximumHold.isFinite {
            DispatchQueue.main.asyncAfter(deadline: .now() + maximumHold) { lease.release() }
        }
        return lease
    }

    private static func ended(in window: UIWindow) {
        guard let entry = entries.first(where: { $0.window === window }), entry.count > 0 else { return }
        entry.count -= 1
        if entry.count == 0 {
            // Its flights have landed: what played through them here is let
            // go (a flight's own content, out of the window, goes with it).
            for root in playThroughRoots.allObjects where root.window === window {
                playThroughRoots.remove(root)
            }
            entries.removeAll { $0 === entry || $0.window == nil }
            NotificationCenter.default.post(name: didChangeNotification, object: window)
        }
    }
}
