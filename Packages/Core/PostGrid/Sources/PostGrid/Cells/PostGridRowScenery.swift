import CoreModels
import DesignSystem
import MediaCore
import UIKit

/// What a twin of a list row wears beside its post: the row's own controls,
/// drawn and never wired, its date and its author's marks. Read off the row,
/// or what the row would draw, by the page that holds it
/// (`PostGridPageView.rowScenery(for:)`), and worn by every twin of a row:
/// the hero's live words (`PostGridWordsFlightCard`, #2985) and a card's own
/// twin (`makeCardTwin`, #2988).
///
/// ⚠️ EACH ANSWER IS THE ROW'S, never the post's. A twin is swapped for the
/// row it stands in for in one frame, so a control, a date or a mark that
/// differs between the two appears or vanishes in that frame: the pop.
public struct PostGridRowScenery {
    /// What the row's closing line is showing beside its counters.
    ///
    /// A value rather than three parameters, because the three are one answer:
    /// they are read together off one row and drawn together into one line,
    /// and a caller that got two of them from the row and the third from a
    /// habit is exactly the mismatch this exists to prevent.
    public struct Actions: Sendable, Equatable {
        public var repost: Bool
        public var bookmark: Bool
        /// The row's share (#2441).
        public var share: Bool
        public var saved: Bool
        /// What the VIEWER has staked on the post when the row's like stakes,
        /// nil when the row's like is a plain counter.
        ///
        /// ⚠️ Without it every staked post flew home with the heart at rest
        /// and turned red in the landing frame — filmed on 2026-09-30, once
        /// the plain row put the resting heart in `.label` beside a red one.
        /// The row reads the wallet (`PostCardStaking`); the twin has to be
        /// told.
        public var stake: Int?

        public init(repost: Bool, bookmark: Bool, share: Bool, saved: Bool, stake: Int? = nil) {
            self.repost = repost
            self.bookmark = bookmark
            self.share = share
            self.saved = saved
            self.stake = stake
        }

        /// A row whose host wired neither control — a profile gallery's, until
        /// it does.
        public static let none = Actions(repost: false, bookmark: false, share: false, saved: false)
    }

    /// The row draws its author's "...": drawn, never wired. Absent on the
    /// twin it pops in; present on a row with none (a viewer's own post) it
    /// pops out.
    public var showsAuthorMenu: Bool
    /// The row's band names its author; a profile's own cards wear the bare
    /// band.
    public var showsAuthorIdentity: Bool
    public var actions: Actions
    /// The ROW's date (`PostGridListRowCell.renderedAgeText`): a compact age
    /// is a function of the clock, and the row worked its own out when it was
    /// configured.
    public var ageText: String?
    /// The row's friends mark (#2300, #2603).
    public var authorMark: PersonRelationMark
    /// The row's Follow (#2419).
    public var authorFollow: AuthorFollowOffer

    public init(
        showsAuthorMenu: Bool = true,
        showsAuthorIdentity: Bool = true,
        actions: Actions = .none,
        ageText: String? = nil,
        authorMark: PersonRelationMark = .none,
        authorFollow: AuthorFollowOffer = .none
    ) {
        self.showsAuthorMenu = showsAuthorMenu
        self.showsAuthorIdentity = showsAuthorIdentity
        self.actions = actions
        self.ageText = ageText
        self.authorMark = authorMark
        self.authorFollow = authorFollow
    }

    /// Dresses `card` as the row, once it is configured with its post.
    @MainActor
    public func dress(_ card: PostGridListRowCell) {
        if showsAuthorMenu { card.showAuthorMenuControlAsScenery() }
        card.showRowActionsAsScenery(
            repost: actions.repost, bookmark: actions.bookmark, share: actions.share, saved: actions.saved
        )
        if let stake = actions.stake { card.showStakeAsScenery(viewerStake: stake) }
        if let ageText { card.overrideAgeText(ageText) }
        card.setAuthorRelationMark(authorMark, animated: false)
        card.setAuthorFollowOffer(authorFollow, animated: false)
    }
}

public extension PostGridRowScenery {
    /// What `row` is drawing beside its post, read off it (#2987): the twin
    /// of a row ON SCREEN — the text page's card, as a close's departing
    /// operand — wears exactly that, so its first frame is the card's.
    @MainActor
    init(drawnBy row: PostGridListRowCell) {
        let shown = row.visibleRowActions
        self.init(
            showsAuthorMenu: row.authorBand.drawsMenu,
            showsAuthorIdentity: row.authorBandModel?.showsIdentity ?? true,
            actions: Actions(
                repost: shown.repost, bookmark: shown.bookmark, share: shown.share, saved: shown.saved,
                stake: row.likesKeepsGlyph ? row.viewerStake : nil
            ),
            ageText: row.renderedAgeText,
            authorMark: row.authorRelationMark,
            authorFollow: row.authorFollowOffer
        )
    }
}

public extension PostGridRowScenery {
    /// A CARD's twin as it rests (#2988): the row's own component at the
    /// card's `size`, bound to the live post, its caption capped at
    /// `captionLines` as the card caps it, wearing this scenery — what a hero
    /// flies for a card whose words are laid out apart from the page's (a
    /// shelf's text card, `ZoomTwinContent`). Laid out once, here, outside
    /// any animation: never again in the air.
    @MainActor
    func makeCardTwin(
        of post: GalleryPost, size: CGSize, imagePipeline: ImagePipeline, captionLines: Int?
    ) -> PostGridListRowCell {
        let card = PostGridListRowCell(frame: CGRect(origin: .zero, size: size))
        card.configure(
            with: post, imagePipeline: imagePipeline,
            showsAuthorIdentity: showsAuthorIdentity, captionLines: captionLines
        )
        dress(card)
        UIView.performWithoutAnimation { card.layoutIfNeeded() }
        return card
    }
}
