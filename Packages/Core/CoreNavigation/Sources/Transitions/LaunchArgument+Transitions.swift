import LaunchArguments

/// The launch arguments the transition engine reads (#2374, #2384): declared
/// here, read through `isPassed` or `value`, never as raw strings.
extension LaunchArgument {
    static let barDump = LaunchArgument("-bar-dump")
    static let grabFrames = LaunchArgument("-grab-frames")
    static let grabGeometry = LaunchArgument("-grab-geometry")
    static let grabLog = LaunchArgument("-grab-log")
    /// `-hero-curve <x1> <y1> <x2> <y2>`: every hero leg's cubic (`HeroTiming`, #3005).
    static let heroCurve = LaunchArgument("-hero-curve")
    /// `-hero-duration <seconds>`: every hero leg's duration (`HeroTiming`, #3005).
    static let heroDuration = LaunchArgument("-hero-duration")
    /// `-hero-landing-dip <depth>`: how deep a bouncing landing dips (`ZoomLandingBounce.heroDip`, #3006).
    static let heroLandingDip = LaunchArgument("-hero-landing-dip")
    /// `-hero-bounce-share <0.5…0.95>`: the progress a bouncing landing's travel takes; the bounce has the rest.
    static let heroBounceShare = LaunchArgument("-hero-bounce-share")
    /// `-hero-bounce-stretch <1…3>`: how much longer a bouncing landing runs than `HeroTiming.duration`.
    static let heroBounceStretch = LaunchArgument("-hero-bounce-stretch")
    /// `-hero-bounce-min-points <pt>`: the least a bouncing landing dips, in points, whatever its size.
    static let heroBounceMinPoints = LaunchArgument("-hero-bounce-min-points")
    static let heroReduceMotion = LaunchArgument("-hero-reduce-motion")
    static let textRevealLog = LaunchArgument("-text-reveal-log")
    static let zoomDemoGrabVertical = LaunchArgument("-zoom-demo-grab-vertical")
    static let zoomInterrupt = LaunchArgument("-zoom-interrupt")
    static let zoomLiveLog = LaunchArgument("-zoom-live-log")
    static let zoomProbe = LaunchArgument("-zoom-probe")
    static let zoomProfile = LaunchArgument("-zoom-profile")
}
