import LaunchArguments

/// The launch arguments CoreNavigation reads (#2374): declared here, read
/// through `isPassed` or `value`, never as raw strings. The transitions' and
/// the instrumentation's are declared in their own targets (#2384).
extension LaunchArgument {
    static let drawerTrace = LaunchArgument("-drawer-trace")
    /// `SwipeTrace` (#2842, design doc 0018): every resolution a gate asks for.
    static let swipeTrace = LaunchArgument("-swipe-trace")
}
