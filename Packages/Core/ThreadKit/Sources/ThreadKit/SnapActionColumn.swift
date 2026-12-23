import DesignSystem
import UIKit

/// The trailing ACTION COLUMN: two Liquid Glass bubbles stacked at the
/// screen's trailing edge that hold the same screen coordinates in BOTH
/// layouts of a post.
///
/// ```
///   media layout                         comments layout
///   ~~~~ band ~~~~~~~~~~~~~~ ╭♥╮          ———————————————————— ╭♥╮
///   caption…                 │1.2K│       ———————————————————— │1.2K│
///   ━━━ progress ━━━         ╰─╯                               ╰─╯
///                            [◉]          [◉][field…    ☺ 〰/↑][◉]
///   [author pill] … [🔖 ⇄] [⋯]            [author pill] … [🔖 ⇄] [⋯]
/// ```
///
/// - Media layout: the like PILL (`SnapRailBoostButton`, #669), from the
///   band's top down to `gap` above the lower bubble — the heart on top and
///   the post's like count under it — and the SOUND bubble
///   (`SnapSoundBubbleButton`, #671) on the composer's field line.
/// - Comments layout of a MEDIA page (#1872, the owner): the column is ONE
///   glass (`SnapGlassColumn`), and the like folds into the sound
///   bubble, which stays in place; closing the comments reveals it from
///   it. A text page's composer draws its own stake pill
///   and rail slot on the same frames, as before. The composer's OWN BUBBLE
///   (#2308) stands on the row just before the slot: the emote button over
///   an empty field, the SEND arrow while there is text (a symbol replace).
/// - The Messages thread and the comments sheet: no column (a conversation
///   has nothing to like); the row's own bubble ends it.
///
/// - ⚠️ AT REST ON A MEDIA PAGE (#2326, the owner 2026-11-11) the whole
///   column stands `SnapChromeView.columnLineLift` higher, its bottom on the
///   caption's letters' line, `captionAboveStrip` over the page strip; it
///   glides down to the coordinates below — the composer's — inside the
///   comments' opening, on the opening's own progress, and back up inside
///   the close. A text page's column never leaves them.
///
/// The like pill and the dropped lower bubble began behind `-snap-like-pill`
/// (#669) and became the layout on 2026-10-08 (#680).
/// - KEYBOARD UP the column still does not move (asked 2026-10-02): only the
///   composer's input row rides the keyboard, widening into the column's
///   width as it rises clear of it (`CommentsInputBar.riseWithKeyboard(of:)`);
///   the bubbles stay on these coordinates, under the keyboard.
///
/// Began as an experiment behind a DEBUG flag (#340, #344); validated
/// 2026-10-01 and made the only layout — the classic one is gone.
///
/// ⚠️ ONE SET OF NUMBERS, two layouts that never see each other. The media
/// layout is constraints inside `SnapChromeView` (band → caption floor →
/// margins), the composer is constraints inside its host (screen bottom). They agree because both read their geometry from here, and
/// `SnapActionColumnLayoutTests` measures both in window coordinates and
/// asserts the frames are EQUAL — if either side's anchoring changes, that
/// test is what says the column moved.
///
/// **THE INPUT ROW RESTS ON THE TOOLBAR** (asked 2026-10-01). The composer's
/// field sits `glassGap` above the toolbar's glass, and the lower bubble sits
/// on the same line (#669): the field, its avatar and the rail slot are one
/// row of `bubbleSize` (#680).
public enum SnapActionColumn {
    /// The bubbles' side: the comment band's height — the like anchor's
    /// square, which the band has always sized. Font-derived, so it follows
    /// the text size the way the anchor does.
    @MainActor public static var bubbleSize: CGFloat { CommentBandMetrics.bandHeight }

    /// From the screen's trailing edge (the chrome's margin) to the column —
    /// the like anchor's inset.
    /// ⚠️ AT THE EDGE, WHERE IT ALWAYS STOOD (the owner, 2026-10-22: #1592
    /// had moved the whole column inboard to clear the edge strip — "il faut
    /// remettre où ils étaient avant"). A leftward drag born on the column
    /// counts as one born at the edge instead (`isOnTrailingColumn`).
    public static let trailingInset: CGFloat = Spacing.md

    /// Between the like bubble and the bubble under it. The like anchor's
    /// bottom is the band's, and the repost bubble's top is the caption
    /// floor's — the band → caption seam.
    public static let gap: CGFloat = Spacing.md

    /// How far the LOWER bubble's bottom stands above the bottom margin line
    /// (the line the feed's safe area stops at, just above the toolbar).
    ///
    /// In the media layout the repost bubble's top is the caption floor's top,
    /// which stands `xl` (the caption's bottom gap) + the floor's two lines
    /// above that line; its bottom is one bubble lower.
    @MainActor static var restingLift: CGFloat {
        Spacing.xl + captionFloorHeight - bubbleSize
    }

    /// The caption's locked box height — exactly TWO primary (body) lines,
    /// matching the composed caption's geometry lock. Reserved by
    /// `captionFloorGuide` on every format so the engagement corner (ticker /
    /// rail / "+") is anchored to a single font-derived constant, agnostic of
    /// whether the caption is a real two-line media caption or a collapsed
    /// text-only placeholder.
    @MainActor public static var captionFloorHeight: CGFloat {
        2 * UIFont.appFont(forTextStyle: .body).lineHeight
    }

    /// ⚠️ MEASURED: how far the floating toolbar's GLASS stands below the
    /// bottom safe-area line — the safe area a screen with a toolbar reports
    /// stops short of the bar's capsules by this much. The SAME 10pt on both
    /// runtimes the app meets, whatever height the bubble draws (the line
    /// moves with the bar):
    /// - iOS 27, iPhone 18 Pro: the app's feed, `-dump-bars` — line 788, glass
    ///   798…846 (48pt bubbles); the package test host's lone ⋯ — line 792,
    ///   glass 802…846 (a 44pt bubble).
    /// - iOS 26.2, iPhone 16e (CI): the package test host, read off the glass
    ///   frame UIKit drew — 10pt, and the field 12pt (`glassGap`) above it.
    /// Not published by UIKit; re-measure if the bar's metrics move —
    /// `SnapActionColumnLayoutTests.theToolbarsGlassStandsWhereTheComposerExpectsIt`
    /// reads it off a real bar on whichever runtime runs the suite, and fails
    /// with the new number. ⚠️ Read the bubble's frame, never its centre less
    /// 24: the 48pt that assumes is the app's bubble, not UIKit's only one —
    /// that arithmetic read iOS 27's drop as 8 and iOS 26's as 10 and made a
    /// per-OS difference out of nothing (#344, 2026-10-01).
    ///
    /// A CONSTANT, NOT A READING. The glass lives in a private floating-bar
    /// container that UIKit lays out after the screen does, and fades in and
    /// out with every push and hero flight; the feed hands its comments panel
    /// the rest line (`setEngagedInsets`) before that bar exists. A composer
    /// resting on the bar's live frame would land a frame late and move with
    /// the bar's own transitions — the item-width feedback family
    /// (`ios27-bar-item-width-traps`, `bar-item-wrapper-drift`).
    static let toolbarGlassDrop: CGFloat = 10

    /// ⚠️ THE ONE GAP between the composer's field and the toolbar's glass:
    /// the gap UIKit itself leaves between two neighbouring glass bubbles in
    /// that same bar, so the field reads as one more member of the bar.
    /// Measured on iOS 27 (iPhone 18 Pro, `-dump-bars`): the toolbar's
    /// attribution capsule ends at 212 and the actions capsule starts at 224,
    /// and the nav bar's wallet badge ends at 198 and the author pill starts
    /// at 210 — 12pt both. Asked 2026-10-01: the field sat too far above the
    /// bar (18pt), then too close (8pt, `sm`); Liquid Glass bars space their
    /// neighbours by one gap, and this is it. Not below 8 (the HIG's spacing
    /// between related controls), not above ~12 (tighter than before was
    /// the point).
    static let glassGap: CGFloat = 12

    /// The composer's INPUT ROW (its bottom edge) above the bottom margin line
    /// at rest: `glassGap` above the toolbar's glass — which is below the
    /// line, so this is the glass drop short of the gap (and may be negative).
    public static var inputRestingGap: CGFloat { glassGap - toolbarGlassDrop }

    /// ⚠️ THE STRIP'S SEAT (#2301, the owner 2026-11-11): the page strip's
    /// line stands this far above the top of the toolbar's glass — it
    /// belongs to the bottom of the screen, as TikTok's progress bar does. No longer the midpoint between
    /// the caption and the glass (#2252).
    public static let stripAboveGlass: CGFloat = 10

    /// The caption's letters end this far above the strip's top (#2301): a
    /// 2 pt line ~10 pt under a line of text read as its underline. Measured
    /// from the letters (`captionLetterDrop`), so it holds at every size.
    public static let captionAboveStrip: CGFloat = 16

    /// The breath over the bottom bar (#1722, the owner): every feed's whole
    /// bottom block — strip, cover, caption, column — stands this much higher
    /// over its toolbar, and the comments' composer rises by it too, so the
    /// column keeps its place. 6 pt: 12 was too much over a toolbar (the
    /// owner tries 4, 6 or 8).
    public static let bottomBreath: CGFloat = 6

    /// Where the bottom bar's glass begins below the chrome's margins line
    /// (#2252): the breath the margins add over the safe-area line, plus the
    /// toolbar's own drop under it. `breathApplied` is false before a feed hands the
    /// chrome its insets: the margins are then the bare safe area.
    public static func glassBelowMargins(breathApplied: Bool = true) -> CGFloat {
        let breath: CGFloat = breathApplied ? bottomBreath : 0
        return breath + toolbarGlassDrop
    }

    // MARK: - The like pill (#669)

    /// What VoiceOver reads on a ♥ pill: "Like", its value, and — a like
    /// being free and one per viewer (#3095, the economy paused) — selected
    /// once liked, with no word of a stake.
    @MainActor public static func readLike(_ button: UIButton, count: Int64?, staked: Int, chargesLikes: Bool) {
        button.accessibilityLabel = "Like"
        button.accessibilityValue = likeAccessibilityValue(likeCount: count, staked: chargesLikes ? staked : 0)
        if !chargesLikes, staked > 0 {
            button.accessibilityTraits.insert(.selected)
        } else {
            button.accessibilityTraits.remove(.selected)
        }
    }

    /// "1.2K likes, you staked 3 points" — the post's count when it is shown,
    /// the viewer's stake when there is any. Nil when there is neither.
    public static func likeAccessibilityValue(likeCount: Int64?, staked: Int) -> String? {
        var parts: [String] = []
        if let likeCount {
            parts.append(likeCount == 1 ? "1 like" : "\(likeCount.formattedCompact()) likes")
        }
        if staked > 0 { parts.append("you staked \(StakeMenu.likes(staked))") }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    /// The like pill's height: from the band's top down to `gap` above the
    /// lower bubble, which rests on the field line. The same on a text page as
    /// on a media one: derived from the margin line, never from the lower
    /// bubble, which a text page's chrome does not show.
    @MainActor public static var likePillHeight: CGFloat { bubbleSize + restingLift - inputRestingGap }

    /// The heart's symbol: an OUTLINE at rest, the points' red FILL once the
    /// viewer has staked (#680).
    public static let heartConfiguration = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)

    /// The heart's drawn height at `heartConfiguration` — the taller of the
    /// two faces it wears (outline at rest, filled once staked), which the
    /// app's own symbols (#1128) do not draw at exactly one height.
    @MainActor static var heartHeight: CGFloat {
        let faces = [LikesSymbol.outlineGlyph, LikesSymbol.glyph].compactMap {
            UIImage.symbol(named: $0, configuration: heartConfiguration)?.size.height
        }
        return faces.max() ?? 15
    }

    /// ⚠️ EVEN GAPS INSIDE THE PILL (#680): top → heart, heart → count, count →
    /// bottom are one gap, the pill's height less the heart and the count,
    /// shared three ways.
    @MainActor static var pillGap: CGFloat {
        max(0, (likePillHeight - heartHeight - countHeight) / 3)
    }

    /// The count's face under the heart: fixed size (#482), like the pill.
    static let countFont = UIFont.monospacedDigitSystemFont(ofSize: 12, weight: .bold)
    /// The count's line, as the button lays it out.
    static var countHeight: CGFloat { countFont.lineHeight }

    /// The like pill's face, the rail's and the composer's alike: the heart
    /// over the count, one `pillGap` apart and from each end.
    ///
    /// ⚠️ THE COUNT IS THE BUTTON'S OWN TITLE (#692), not a label laid over
    /// it: a sibling sat on the glass without being part of it — it did not
    /// move with the press and was not drawn as the glass's content, and it
    /// read as pasted on (the owner, on a device).
    /// Over media (the media page's column, #2777) the heart at rest is
    /// filled in the ink, not outlined: a thin outline gets lost on a busy
    /// picture, and the stake's pink still says the state.
    @MainActor public static func likeConfiguration(
        _ base: UIButton.Configuration, staked: Bool, count: Int64?, ink: UIColor, overMedia: Bool = false
    ) -> UIButton.Configuration {
        var config = base
        // ⚠️ THE HEART IS THE BUTTON'S OWN IMAGE in both faces (#1182): the
        // filled one carries its own colour (`.alwaysOriginal`). It used to be
        // a `LikesHeartView` laid over the glass — it read as pasted on, and
        // smaller than the outline (the owner, on a device). The hearts are
        // solid since #1178, so no gradient needs the overlay.
        config.image = LikesSymbol.likeImage(staked: staked, overMedia: overMedia, heartConfiguration)
        config.baseForegroundColor = ink
        config.cornerStyle = .capsule
        guard let count else {
            config.attributedTitle = nil
            config.contentInsets = heartInsets
            return config
        }
        var title = AttributedString(count.formattedCompact())
        title.font = countFont
        config.attributedTitle = title
        config.titleLineBreakMode = .byClipping
        config.imagePlacement = .top
        config.imagePadding = pillGap
        config.contentInsets = NSDirectionalEdgeInsets(top: pillGap, leading: 0, bottom: pillGap, trailing: 0)
        return config
    }

    /// The button insets that put the heart one `pillGap` below the pill's
    /// top: the image centres in what the insets leave, which is exactly the
    /// heart's height.
    @MainActor static var heartInsets: NSDirectionalEdgeInsets {
        NSDirectionalEdgeInsets(
            top: pillGap, leading: 0, bottom: max(0, likePillHeight - pillGap - heartHeight), trailing: 0
        )
    }

}

/// The layer the action column's two buttons live in (#695): mounted by the
/// cell above the page's chrome, transparent to every touch but the buttons'.
public final class SnapActionColumnLayer: UIView {
    public override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}
