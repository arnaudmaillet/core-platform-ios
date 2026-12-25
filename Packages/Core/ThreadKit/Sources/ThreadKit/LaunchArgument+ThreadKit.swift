import LaunchArguments

/// The launch arguments ThreadKit reads (#2374, #2380): declared here, read
/// through `isPassed` or `value`, never as raw strings. The composer's QA
/// switches, which moved here with it.
extension LaunchArgument {
    static let composerDraft = LaunchArgument("-composer-draft")
    static let composerDraftKeep = LaunchArgument("-composer-draft-keep")
    static let composerKeyboardQa = LaunchArgument("-composer-keyboard-qa")
    static let emoteKeyboardQa = LaunchArgument("-emote-keyboard-qa")
    static let gestureLog = LaunchArgument("-gesture-log")
    /// `-quick-composer-demo line|fold|peek` (#2913): the quick composer,
    /// once up, wears a one-line draft, a folded long one, or the bubble
    /// tapped over it — the states a finger reaches, for captures.
    static let quickComposerDemo = LaunchArgument("-quick-composer-demo")
    /// `-quick-composer-white-frame` (#2913): a white picture under the
    /// composer, #2760's legibility measure.
    static let quickComposerWhiteFrame = LaunchArgument("-quick-composer-white-frame")
    /// `-quick-composer-probe [<step>@<ms>,…]` (#3170): the quick composer's
    /// field against the keys, every frame (`QuickComposerProbe`), and its
    /// scripted steps: `down`, `up`, `panel`, `line`, `long`.
    static let quickComposerProbe = LaunchArgument("-quick-composer-probe")
}
