import LaunchArguments

/// `-swipe-trace` (DEBUG, #2842, design doc 0018): one line per resolution a
/// recogniser's gate asks for — who asked, the slot, the winner and the
/// level that decided. A swipe that does nothing has many causes (the slot
/// misread, a block, content under the finger, no tab beside) and only these
/// lines tell them apart, since the simulator takes no injected touches.
public enum SwipeTrace {
    public static func log(_ gate: @autoclosure () -> String, slot: SwipeSlot, resolution: SwipeResolution) {
        #if DEBUG
        guard isTracing else { return }
        print("[swipe] \(gate()) \(slot) → \(resolution.winner) (\(resolution.level))")
        #endif
    }

    #if DEBUG
    private static let isTracing = LaunchArgument.swipeTrace.isPassed()
    #endif
}
