import LaunchArguments
#if DEBUG
import Synchronization
#endif

/// `-swipe-trace` (DEBUG, #2842, design doc 0018): one line per resolution a
/// recogniser's gate asks for — who asked, the slot, the winner and the
/// level that decided. A swipe that does nothing has many causes (the slot
/// misread, a block, content under the finger, no tab beside) and only these
/// lines tell them apart, since the simulator takes no injected touches.
///
/// The swipe overlay (#2843, DebugTools) keeps the last one on screen.
public enum SwipeTrace {
    public static func log(_ gate: @autoclosure () -> String, slot: SwipeSlot, resolution: SwipeResolution) {
        #if DEBUG
        record(Drag(gate: gate(), slot: slot, resolution: resolution))
        guard isTracing else { return }
        print("[swipe] \(gate()) \(slot) → \(resolution.winner) (\(resolution.level))")
        #endif
    }

    #if DEBUG
    private static let isTracing = LaunchArgument.swipeTrace.isPassed()

    /// What a gate answered for a drag, for the overlay.
    public struct Drag: Equatable, Sendable {
        public let gate: String
        public let slot: SwipeSlot
        public let resolution: SwipeResolution
        let at: ContinuousClock.Instant

        public init(
            gate: String, slot: SwipeSlot, resolution: SwipeResolution, at: ContinuousClock.Instant = .now
        ) {
            self.gate = gate
            self.slot = slot
            self.resolution = resolution
            self.at = at
        }

        /// Whether this answer still speaks for the drag once `next` came.
        ///
        /// One drag from the leading edge is asked twice: by UIKit's edge pop,
        /// as an edge slot, and by its full-surface pop, always as the
        /// interior one (`NativePopGate`). The edge slot is where the finger
        /// was, so it is the drag's.
        func outranks(_ next: Drag) -> Bool {
            slot.isEdge && !next.slot.isEdge && slot.interior == next.slot && next.at - at < .milliseconds(200)
        }
    }

    private struct Recording {
        var isOn = false
        var last: Drag?
    }

    private static let recording = Mutex(Recording())

    /// Whether the last drag is kept. Off: nothing is, and a gate costs a
    /// lock. Turning it off forgets it.
    public static var isRecording: Bool {
        get { recording.withLock { $0.isOn } }
        set { recording.withLock { $0 = Recording(isOn: newValue, last: newValue ? $0.last : nil) } }
    }

    /// The last drag a gate answered for, while recording.
    public static var lastDrag: Drag? { recording.withLock { $0.last } }

    private static func record(_ drag: @autoclosure () -> Drag) {
        guard isRecording else { return }
        let drag = drag()
        recording.withLock { state in
            if state.last?.outranks(drag) != true { state.last = drag }
        }
    }
    #endif
}
