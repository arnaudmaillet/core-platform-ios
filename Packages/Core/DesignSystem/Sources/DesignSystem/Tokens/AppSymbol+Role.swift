import UIKit

/// THE RULE FOR OUTLINE AND FILL: BY ROLE (#2777, the owner's choice,
/// 2026-12-07). A glyph's role comes from WHERE it is drawn, not from the
/// symbol: the same heart is a control in a text post's row and a glyph over
/// media on the full-screen post.
///
/// | Role | At rest | When on | Examples |
/// |---|---|---|---|
/// | `control`: a control in chrome (bars, rows, menus, sheets, a plain ground) | outline | fill | the post row ♥ ☆ ↗ 💬, the bell, a tab, a filter, Edit, Copy, Search |
/// | `mark`: not a control (a label, a badge, a status) | fill | — | the friends glyph after a name, the crown beside an amount, a channel's megaphone, a lock badge, a tile's ▶ |
/// | `overMedia`: drawn over a picture or a video | fill | fill, the state in colour | the full-screen post's column, the map faces' badges |
/// | `primary`: the screen's main action, prominent, on its disc or capsule | fill | — | Send in the composers |
///
/// - **The fill means "on" for a control**, and only there: a filled Share
///   beside an empty heart would read as active when there is nothing to
///   activate (the reason "fill when there is no state" was set aside).
/// - **Over media the state moves to the colour**: a thin outline gets lost
///   on a busy picture (TikTok's choice). The ground decides: the black bar
///   under the media (#2748) is not over media, so its glyphs are controls.
/// - **Unchanged by the rule**: the tab bar (already a control), the system
///   glyphs the family does not cover, `ellipsis`, the table rows' disclosure
///   arrows. Menus are controls at rest: outline.
/// - **The owner's exceptions, by glyph** (#2894): the emote is filled as a
///   control too, at rest and on (`alwaysFilled`): the comment and message
///   bars, the emote keyboard's toggle, the picker's tab, the media editor's
///   stickers. Settings' rows name it by name and keep the page's outline.
///   Two sites take the outline where their role fills, both primary
///   buttons: the inbox's ✎ compose (`MessagesInboxViewController`, #2894)
///   and the guest's Sign in door (`CreateBarItem`, the owner 2026-12-18,
///   #3013). All are listed in `dev/symbols/family/ROLES.md`.
/// - **Call sites ask by role** (`image(role:isOn:_:)`, `shape(role:isOn:)`)
///   and never name a fill case by hand; `SymbolRoleGuardTests` (RepoGuards)
///   holds them to it, with its listed exceptions.
public enum SymbolRole: Sendable, Equatable {
    case control
    case mark
    case overMedia
    case primary
}

public extension AppSymbol {
    /// The glyph's outline: itself for an outline, or the outline its fill
    /// pairs with (`bell` for `bellFill`). A glyph drawn filled only (play,
    /// pause) is its own outline.
    var outline: AppSymbol {
        guard rawValue.hasSuffix(Self.fillSuffix) else { return self }
        return AppSymbol(rawValue: String(rawValue.dropLast(Self.fillSuffix.count))) ?? self
    }

    /// The glyph's fill: itself for a fill, or the fill its outline pairs
    /// with. A glyph drawn as an outline only (the badged bell, the unpin,
    /// the login door) is its own fill.
    var filled: AppSymbol {
        guard !rawValue.hasSuffix(Self.fillSuffix) else { return self }
        return AppSymbol(rawValue: rawValue + Self.fillSuffix) ?? self
    }

    /// Whether this case is a fill.
    var isFill: Bool { rawValue.hasSuffix(Self.fillSuffix) }

    /// The shape `role` draws in `isOn` state: a control's outline at rest
    /// and fill when on; every other role's fill.
    func shape(role: SymbolRole, isOn: Bool = false) -> AppSymbol {
        switch role {
        case .control: isOn || Self.alwaysFilled.contains(outline) ? filled : outline
        case .mark, .overMedia, .primary: filled
        }
    }

    /// The glyph by role and state, as a template image sized by
    /// `configuration` (see `shape(role:isOn:)`).
    func image(
        role: SymbolRole, isOn: Bool = false, _ configuration: UIImage.SymbolConfiguration? = nil
    ) -> UIImage? {
        shape(role: role, isOn: isOn).image(configuration)
    }

    /// The glyph's name by role and state, for a component that takes a
    /// symbol name (`UIImage.symbol(named:)`).
    func name(role: SymbolRole, isOn: Bool = false) -> String {
        shape(role: role, isOn: isOn).rawValue
    }

    /// The glyphs a control draws filled at rest too: the owner's exception
    /// to the control's outline (#2894): the emote and sticker glyph.
    static let alwaysFilled: Set<AppSymbol> = [.emote]

    private static let fillSuffix = ".fill"
}
