import LaunchArguments

/// One like and one reaction per viewer (#3084, epic #3075; the owner,
/// 2026-12-21: « un tap sur n'importe quel emote ou icone de like est unitaire
/// et se retire au second tap »), behind `-reaction-toggle` until the owner's
/// device check.
///
/// - **A post's ♥**, on every surface that likes a post: a tap gives the
///   like, a second tap takes it back (`StakeSession`, the one stake path).
/// - **A comment's ♥**: the same rule (`PostDetailViewModel.likeComment`).
/// - **An emote of the reaction rail or its panel**: once per emote per
///   viewer, given and taken back the same way, and no comment posted
///   (`SnapReactionRail`).
///
/// The ONE read of the flag: every place that follows the rule asks here,
/// once, when it is built.
public enum ReactionToggle {
    /// Whether a like or a reaction is one per viewer, given and taken back
    /// by the same tap.
    public static var isOn: Bool { DebugFlags.isOn("-reaction-toggle") }
}
