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
    /// `-hero-duration <seconds>`: a hero's duration onto its page (`HeroTiming`, #3005).
    static let heroDuration = LaunchArgument("-hero-duration")
    /// `-hero-close-duration <seconds>`: a hero's duration onto its source, any bounce included (#3130).
    static let heroCloseDuration = LaunchArgument("-hero-close-duration")
    /// `-hero-landing-dip <depth>`: how deep a bouncing landing dips (`ZoomLandingBounce.heroDip`, #3006).
    static let heroLandingDip = LaunchArgument("-hero-landing-dip")
    /// `-hero-bounce-share <0.5…0.95>`: the progress a bouncing landing's travel takes; the bounce has the rest.
    static let heroBounceShare = LaunchArgument("-hero-bounce-share")
    /// `-hero-bounce-min-points <pt>`: the least a bouncing landing dips, in points, whatever its size.
    static let heroBounceMinPoints = LaunchArgument("-hero-bounce-min-points")
    /// `-hero-split`: one line per opening, the finger's lift to the first moving frame in steps (`HeroOpeningSplit`, #3206).
    static let heroSplit = LaunchArgument("-hero-split")
    static let heroReduceMotion = LaunchArgument("-hero-reduce-motion")
    static let zoomDemoGrabVertical = LaunchArgument("-zoom-demo-grab-vertical")
    static let zoomInterrupt = LaunchArgument("-zoom-interrupt")
    static let zoomLiveLog = LaunchArgument("-zoom-live-log")
    static let zoomProbe = LaunchArgument("-zoom-probe")
    static let zoomProfile = LaunchArgument("-zoom-profile")
}
