import LaunchArguments

/// One like and one reaction per viewer (#3084, epic #3075; the owner,
/// 2026-12-21: « un tap sur n'importe quel emote ou icone de like est unitaire
/// et se retire au second tap »).
///
/// - **A post's ♥**, on every surface that likes a post: a tap gives the
///   like, a second tap takes it back (`StakeSession`, the one like path).
/// - **A comment's ♥**: the same rule (`PostDetailViewModel.likeComment`).
/// - **An emote of the reaction rail or its panel**: once per emote per
///   viewer, given and taken back the same way, and no comment posted
///   (`SnapReactionRail`).
///
/// **The rule since #3095**: the economy is paused, and a like is the
/// viewer's one like, free. With `-economy`, every tap stakes again, unless
/// `-reaction-toggle` keeps the rule there too — one stake per viewer, still
/// costing its point (#3084). That is all the flag does now.
///
/// The ONE read of the flag: every place that follows the rule asks here,
/// once, when it is built.
public enum ReactionToggle {
    /// Whether a like or a reaction is one per viewer, given and taken back
    /// by the same tap.
    public static var isOn: Bool { !Economy.isOn || holdsWithStakes }

    /// `-reaction-toggle`: the rule kept while a like costs a point.
    static var holdsWithStakes: Bool { DebugFlags.isOn("-reaction-toggle") }
}
