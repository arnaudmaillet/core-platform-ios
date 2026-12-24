import DesignSystem
import MediaCore
import PostSurfaces
import ThreadKit
import UIKit

/// What the action column asks of the chrome (#2521): whether the page carries
/// media, the image pipeline its sound cover loads through, the wheel it
/// carries in its layer, the two stations it stands its bubbles on, and the
/// lift its glide drops by.
@MainActor
protocol SnapChromeActionColumnHost: UIView {
    var hasMedia: Bool { get }
    var imagePipeline: ImagePipeline? { get }
    var shortcutRail: SnapShortcutRailView { get }
    var boostStation: UIView { get }
    var soundStation: UIView { get }
    var currentColumnLineLift: CGFloat { get }
    /// The author line stands on it (#2651).
    var captionLabel: SnapCaptionLabel { get }
    /// The danmaku ends where the wheel stands, if it does (#3089).
    var commentSurfaces: SnapChromeCommentSurfaces { get }
}

/// The page's action column, out of `SnapChromeView` (#2521): the like pill and
/// the sound bubble, their one glass (`SnapGlassColumn`) and the wheel's layer,
/// mounted above the chrome by the cell; the bubble's tap, hold and way back,
/// the like count, the column's ink and its glide with the comments (#2326).
/// The chrome keeps the stations and every constraint against them, and
/// builds this in its `init` (`buildLayout` reaches the like pill).
@MainActor
final class SnapChromeActionColumn {
    private unowned let host: any SnapChromeActionColumnHost

    // MARK: The action column (#695)
    //
    // ⚠️ ONE COLUMN FOR BOTH LAYOUTS. The like pill and the sound bubble are
    // the page's — and they stay on screen when the comments take the page,
    // where the composer used to draw a SECOND pill and slot on the same
    // frames and the two crossfaded (the owner, on a device: "it looks
    // replaced"). The composer now only reserves their room.
    //
    // So the two buttons live in `columnLayer`, which the owning cell mounts
    // ABOVE this chrome (`installActionColumn(in:)`): this view's engagement
    // fade, a single container alpha, never reaches them. They are framed by
    // two invisible STATIONS that keep every constraint the buttons had —
    // the caption, the band and the composer's reserved room all stop short
    // of the same places. A chrome nobody installs (the hero flight's
    // replica) keeps the layer inside itself, as before.

    /// The wheel's own layer in the column's, faded with the chrome through
    /// the comments' engagement — the fade it had as the chrome's child.
    let railLayer = SnapActionColumnLayer()
    /// The fixed boost affordance: a Liquid Glass circle filling the
    /// square where the rail overlaps the ticker band (diameter == the
    /// band's height), the zone's ONLY layer — the old frosted backdrop
    /// chip was removed in its favor. A chrome sibling ABOVE the rail
    /// (never a scroll subview), so it holds still while emotes scroll —
    /// and escapes the rail's edge-fade mask, which would otherwise
    /// dissolve it. The rail reserves its bottom strip
    /// (`bottomReservedInset`) so nothing settles behind it; the band's
    /// bubbles are born under this glass and slide out of its seam.
    /// Present on every MEDIA page and no text page — set from `configure`,
    /// never from the stream (see there for why the band's hidden state is
    /// the wrong authority for it).
    let boostButton = SnapRailBoostButton()
    /// The like pill's receipts, DesignSystem's `StakeReceipt` (#2529). They
    /// float in the column's layer, ABOVE the wheel's (#2553): floated in the
    /// chrome, which lies under the whole column, the "+N" rose behind the
    /// reaction emojis.
    private(set) lazy var boostReceipts = StakeReceipt(
        anchor: boostButton, host: columnLayer, style: .regular, ground: .media
    )
    /// The post's like count on the like button's corner (#668) — or, in the
    /// like pill (#669), under its heart.
    /// The post's like count — `configure`'s, then the live one
    /// (`setPostLikeCount`), the viewer's stake in it.
    private var postLikeCount: Int64?
    /// The SOUND bubble (#671), under the like pill on the field line, beside
    /// the caption and the page strip — see `SnapActionColumn`. Media chrome,
    /// like the pill (`applySoundVisibility`).
    let soundBubble = SnapSoundBubbleButton()
    /// The default layout's Share (#2651): ☆ over it in one bubble, the
    /// slot's face (#1999) on its own station — the sound keeps the bottom.
    let shareBubble = SnapSoundBubbleButton()
    /// The toolbar's ☆, in the column (#2651): ☆ over Share in one bubble.
    let saveBubble = SnapColumnSaveButton()
    /// The save star was tapped (#2408): the screen toggles the post's saved
    /// state and draws it back (`setSaved`).
    var onSaveRequested: (() -> Void)?
    /// (#2704, the owner 2026-12-04): a TEXT page's like is its post's
    /// card's, so the column floats no pill over the composer, and a short
    /// comment list rests on it. Set by the screen on its pages; a media page
    /// keeps its pill.
    var likeInCard = false {
        didSet {
            guard likeInCard != oldValue else { return }
            applyLikePillVisibility()
        }
    }

    /// A media page under the default layout (#3044, #3060,
    /// `SnapChromeView.setActionsOnAuthorLine`): ♥ ☆ ↗ stand on the author
    /// line, so the column keeps the sound alone, bare (#3143), and the
    /// caption and the sound make one row of 40 pt.
    var actionsOnAuthorLine = false {
        didSet {
            guard actionsOnAuthorLine != oldValue else { return }
            applyLikePillVisibility()
            applySoundVisibility()
        }
    }

    /// THE SOUND STANDS BARE where the column holds nothing else (#3143): on
    /// a media page glass means a fixed control, and the sound is the post's.
    private var soundStandsBare: Bool { actionsOnAuthorLine && host.hasMedia }
    /// The bare cover's shape. Tests hand in their own.
    var bareCoverShape: @MainActor () -> SoundRecordGlass.Bare = { SnapMediaCover.shape() }

    /// ⚠️ TWO GLASSES, BOTH OFF: the column's one glass (#1872) is around the
    /// bubble, which draws none of its own there.
    private func applySoundGround() {
        soundBubble.bareCover = soundStandsBare ? bareCoverShape() : nil
        glassColumn.bareItems = soundStandsBare ? [ColumnItem.sound] : []
    }

    /// The bare cover's place against its station: on the station's centre
    /// line, its right edge on the page's margin, facing the author's face at
    /// the other one (the station ends nearer the screen's edge, where its
    /// glass did). A 44 pt target, the cover at its centre.
    static func bareSoundFrame(station: CGRect) -> CGRect {
        let side = AppControl.Metrics.minimumHitSide
        let right = station.maxX - (Spacing.lg - SnapActionColumn.trailingInset)
        let centre = CGPoint(x: right - SoundRecordGlass.Bare.side / 2, y: station.midY)
        return CGRect(x: centre.x - side / 2, y: centre.y - side / 2, width: side, height: side)
    }

    /// The sound station's 40 pt square on the caption's centre (#3044),
    /// and the chrome's own size and line it stands in for.
    var rowSound: [NSLayoutConstraint] = []
    var stationOwnConstraints: [NSLayoutConstraint] = []

    private var likePillHidden: Bool { (likeInCard && !host.hasMedia) || (actionsOnAuthorLine && host.hasMedia) }

    private func applyLikePillVisibility() {
        let hidden = likePillHidden
        guard boostButton.isHidden != hidden else { return }
        boostButton.isHidden = hidden
        glassColumn.refresh(animated: false)
    }
    let columnLayer = SnapActionColumnLayer()
    /// The column's bubbles as ONE glass (#1872): the like and the sound
    /// fuse, split and fold into the sound — the
    /// buttons are its items, on their stations.
    let glassColumn = SnapGlassColumn()
    /// Where `columnLayer` is mounted: this chrome, or the cell's content.
    private weak var columnHost: UIView?
    /// What the sound bubble draws for the represented post — nil when the
    /// post has no sound bubble (the feed pushes it, `setSoundFace`).
    private var soundFace: SnapSoundFace?
    /// The sound bubble was tapped: open the sound sheet (#683).
    var onSoundSheetRequested: (() -> Void)?
    /// The sound bubble's way back was tapped (#1929): the stream goes back
    /// to its start.
    var onSoundReturnRequested: (() -> Void)?
    /// The bubble wears the post's Share (#1999) and was tapped.
    var onShareRequested: (() -> Void)?
    /// Whether the way back's hold arms Share (#1999): a media page's.
    private var holdArmsShare = false
    /// The way back's hold (#1929): the disc rises with the cover, and once
    /// full the sound sheet opens — the bubble's own tap action.
    private(set) var soundHold: HoldToArmPresenter?

    init(host: any SnapChromeActionColumnHost) {
        self.host = host
    }

    /// The column's glass, the wheel's layer and the bubble's tap and hold —
    /// the chrome's `installSoundBubble`, in its turn.
    func assemble() {
        // The buttons are the glass column's items (#1872): the column is
        // their one glass, standing them on their stations.
        boostButton.drawsGlass = false
        soundBubble.drawsGlass = false
        shareBubble.drawsGlass = false
        shareBubble.setSharesPost(true)
        shareBubble.isHidden = true
        saveBubble.isHidden = true
        let items: [(String, UIView)] = [
            (ColumnItem.like, boostButton), (ColumnItem.sound, soundBubble),
            (ColumnItem.share, shareBubble), (ColumnItem.save, saveBubble),
        ]
        for (id, button) in items {
            button.translatesAutoresizingMaskIntoConstraints = true
            glassColumn.register(button, for: id)
        }
        glassColumn.anchorID = ColumnItem.sound
        glassColumn.gap = SnapActionColumn.gap
        glassColumn.layout = { [weak self] in self?.columnSlots() ?? [] }
        glassColumn.frame = columnLayer.bounds
        glassColumn.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        columnLayer.addSubview(glassColumn)
        // The wheel over the glass (#1872), its capsule in it.
        railLayer.frame = columnLayer.bounds
        railLayer.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        columnLayer.addSubview(railLayer)
        let capsule = host.shortcutRail.capsule
        capsule.likeHeight = SnapActionColumn.likePillHeight
        capsule.onLikeCover = { [weak self] cover in self?.glassColumn.setCover(ColumnItem.like, amount: cover) }
        capsule.onReturnShown = { [weak self] shown in self?.boostButton.setShowsReturn(shown) }
        boostButton.onReturn = { [weak capsule] in capsule?.returnToRest() }
        installWheel(true)
        mountColumn(in: host)
        soundBubble.onTap = { [weak self] in self.map { $0.bubbleTapped($0.soundBubble) } }
        shareBubble.onTap = { [weak self] in self.map { $0.bubbleTapped($0.shareBubble) } }
        saveBubble.onTap = { [weak self] in self?.onSaveRequested?() }
        // No hold of its own since #1931 (no in-app mute): only the way back
        // has one, arming the sheet (#1929).
        let hold = HoldToArmPresenter(view: soundBubble) { [weak self] in
            guard let self else { return .picture(nil) }
            return soundBubble.sharesPost ? .symbol(CommentsInputBar.shareRailSymbol) : .picture(soundBubble.coverImage)
        }
        // The hold arms the slot's own action (#1929): the sheet, or Share
        // on a media page's Share (#1999).
        hold.onFire = { [weak self] in
            guard let self else { return }
            if soundBubble.sharesPost { onShareRequested?() } else { onSoundSheetRequested?() }
        }
        hold.isEnabled = false
        soundHold = hold
    }

    /// A tap on a bubble wearing the sound's face, Share or the way back.
    private func bubbleTapped(_ bubble: SnapSoundBubbleButton) {
        if bubble.showsReturn {
            onSoundReturnRequested?()
        } else if bubble.sharesPost {
            onShareRequested?()
        } else {
            onSoundSheetRequested?()
        }
    }

    /// The column item (the sound cover, the like, the share and save)
    /// under `point`, if one takes touches there.
    func columnItemHit(at point: CGPoint, with event: UIEvent?) -> UIView? {
        for item in [soundBubble, shareBubble, saveBubble, boostButton] as [UIView] {
            guard !item.isHidden, item.alpha > 0.01, item.isUserInteractionEnabled, item.window != nil else { continue }
            let local = host.convert(point, to: item)
            guard item.point(inside: local, with: event), let hit = item.hitTest(local, with: event) else { continue }
            return hit
        }
        return nil
    }

    /// Scrolled away from the comments' start (#1929): the sound bubble
    /// offers the way back to the top, and its sheet moves to a hold — kept
    /// for VoiceOver as a custom action.
    /// On the default layout the way back is Share's bubble's (#2651): it
    /// follows the slot's face, as it did on the sound's bubble (#1999). The
    /// classic Share is the sound's bubble wearing it.
    func setSoundShowsReturn(_ shows: Bool, down: Bool = false, animated: Bool = true) {
        let bubble = hasOwnShareBubble ? shareBubble : soundBubble
        guard shows != bubble.showsReturn || down != bubble.returnPointsDown else { return }
        bubble.setShowsReturn(shows, down: down, animated: animated)
        applySoundHold()
    }

    /// The way back's hold, and VoiceOver's road to the sheet, as the
    /// bubble stands: only on the chevron, only for a sound the post plays.
    private func applySoundHold() {
        let returns = soundBubble.showsReturn
        // Over Share (#1999) the hold arms Share on a media page — "a hold
        // arms its own action" — and nothing on a text page.
        let armsSheet = returns && !soundBubble.sharesPost && soundFace?.isAvailable == true
        let armsShare = returns && soundBubble.sharesPost && holdArmsShare
        soundHold?.isEnabled = armsSheet || armsShare
        if armsSheet {
            soundBubble.accessibilityCustomActions = [
                UIAccessibilityCustomAction(name: "Sound") { [weak self] _ in
                    self?.onSoundSheetRequested?()
                    return true
                },
            ]
        } else if returns, soundBubble.sharesPost {
            // Share stays reachable with the chevron up: VoiceOver's road.
            soundBubble.accessibilityCustomActions = [
                UIAccessibilityCustomAction(name: "Share") { [weak self] _ in
                    self?.onShareRequested?()
                    return true
                },
            ]
        } else {
            soundBubble.accessibilityCustomActions = nil
        }
        // Share's own bubble keeps its VoiceOver road with the chevron up.
        shareBubble.accessibilityCustomActions = shareBubble.showsReturn ? [
            UIAccessibilityCustomAction(name: "Share") { [weak self] _ in
                self?.onShareRequested?()
                return true
            },
        ] : nil
    }

    /// The bubble as the post's Share (#1999) on a pushed page: a text
    /// page's column is Share alone on the sound's frame, a media page's
    /// ends on Share where the sound was (the sound moves to the footer).
    /// `holdArmsShare`: the way back's hold arms Share — a media page's.
    func setSlotSharesPost(_ shares: Bool, holdArmsShare: Bool = false) {
        slotSharesPost = shares
        self.holdArmsShare = shares && holdArmsShare
        applySlot()
    }

    /// What the page asked of the slot (`setSlotSharesPost`).
    private var slotSharesPost = false

    /// The slot's face as the layout stands: the sound's bubble wears Share
    /// on the classic layout (#1999); on the default one Share has a bubble
    /// of its own and the sound keeps its face (#2651).
    private func applySlot() {
        soundBubble.setSharesPost(slotSharesPost && !hasOwnShareBubble)
        applySoundHold()
        applySoundVisibility()
    }

    /// The sound bubble: shown for a post with a face — every media post has
    /// one, greyed when it has no sound — or wearing a pushed text page's
    /// Share (#1999), on the same frame.
    func applySoundVisibility() {
        soundBubble.isHidden = soundFace == nil && !soundBubble.sharesPost
        applySoundGround()
        // On a media page ☆ and ↗ are the author line's (#3044).
        shareBubble.isHidden = !hasOwnShareBubble || actionsOnAuthorLine
        saveBubble.isHidden = !hasOwnShareBubble || actionsOnAuthorLine
        // The glass column stands what shows (#1872).
        host.setNeedsLayout()
    }

    /// The sound bubble's face for the represented post (#671): its cover, the
    /// mute state, greyed for a post with no audio; nil for none.
    func setSoundFace(_ face: SnapSoundFace?) {
        soundFace = face
        soundBubble.setFace(face, pipeline: host.imagePipeline)
        applySoundHold()
        applySoundVisibility()
    }

    /// Turns the sound bubble's cover while the post plays — where it is a
    /// record: a media page's tile stands still (#3143).
    func setSoundSpinning(_ spinning: Bool) {
        soundBubble.setSpinning(spinning)
    }

    // MARK: - The layouts (#2651)

    /// The screen's layout (`setLayout`).
    private var layoutRequested = SnapPageLayout.classic
    /// The column as it stands: the screen's layout on a media page, the
    /// classic like, sound and wheel on a text page always.
    ///
    /// ```
    ///   classic       ♥ ⟨emotes⟩ ↗       the sound's bubble wearing Share
    ///   authorOnTop   (☆/↗) ◉            ☆ over Share, one bubble, then
    ///                                    the sound; the like is the
    ///                                    footer's ❤️ (#2651)
    /// ```
    private(set) var shownLayout = SnapPageLayout.classic
    /// Share has a bubble of its own and the sound keeps its face: the
    /// default layout, since ◉ left the toolbar for the column (#2651).
    var hasOwnShareBubble: Bool { shownLayout == .authorOnTop }
    /// The controls the classic page does not have, for the chrome's tap
    /// arbitration: none on the classic page, so it declares exactly what it
    /// did.
    var layoutInteractionRoots: [UIView] {
        switch shownLayout {
        case .authorOnTop:
            [saveBubble, shareBubble, authorLine]
                + (SnapPageFooter.installed(in: host)?.interactionRoots ?? [])
        case .classic: []
        }
    }

    /// The default layout's author line, directly above the caption (#2651):
    /// a control of the page beside the column, built the first time it shows;
    /// the screen binds it to the page's author (`applyColumnLayout`).
    var authorLine: SnapAuthorLineView {
        if let builtAuthorLine { return builtAuthorLine }
        let line = SnapAuthorLineView()
        line.isHidden = true
        line.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(line)
        let beforeColumn = line.trailingAnchor.constraint(
            lessThanOrEqualTo: host.soundStation.leadingAnchor, constant: -Spacing.md
        )
        authorLineEnds = (beforeColumn, line.trailingAnchor.constraint(equalTo: host.soundStation.trailingAnchor))
        NSLayoutConstraint.activate([
            line.leadingAnchor.constraint(equalTo: host.captionLabel.leadingAnchor),
            beforeColumn,
            line.bottomAnchor.constraint(
                equalTo: host.captionLabel.topAnchor, constant: -SnapAuthorLineView.Metrics.captionGap
            ),
        ])
        builtAuthorLine = line
        return line
    }

    private var builtAuthorLine: SnapAuthorLineView?
    /// The line's end: short of the sound column, or — the actions on it
    /// (#3044) — on the column's outer edge, ♥ there.
    private var authorLineEnds: (beforeColumn: NSLayoutConstraint, columnEdge: NSLayoutConstraint)?

    /// The page's actions on the author line (#3044), or off it (nil): the
    /// line runs to the column's outer edge while it holds them.
    func setLineActions(_ group: SnapAuthorLineActions?) {
        let line = authorLine
        line.setActions(group)
        guard let ends = authorLineEnds else { return }
        // Off before on: the two never stand together.
        let (on, off) = group == nil ? (ends.beforeColumn, ends.columnEdge) : (ends.columnEdge, ends.beforeColumn)
        off.isActive = false
        on.isActive = true
    }
    /// The default layout's stations: ☆ on Share's, Share on the sound's
    /// (#2651).
    private lazy var pairStations = SnapColumnPairStations(in: host, sound: host.soundStation, pill: host.boostStation)

    /// The screen's layout for this chrome (a spare chrome is built before it
    /// knows): `configure` applies it to the page — a media page's column only.
    func setLayout(_ layout: SnapPageLayout) {
        guard layout != layoutRequested else { return }
        layoutRequested = layout
        applyLayout()
    }

    /// Stands the column for the layout and the page: the wheel in or out,
    /// the slot's face, the layout's bubbles shown or hidden, and the stake
    /// menu's balance line (#2651: the balance leaves the top bar for it).
    private func applyLayout() {
        let layout = host.hasMedia ? layoutRequested : .classic
        boostButton.showsBalanceLine = layout.showsBalanceInStakeMenu
        guard layout != shownLayout else { return }
        shownLayout = layout
        if layout == .authorOnTop { authorLine.isHidden = false } else { builtAuthorLine?.isHidden = true }
        // ⚠️ NOT INSTALLED, NOT HIDDEN (#2408): no wheel means no scroll
        // lock, no capsule glass in the column and no slot in the flight's
        // replica — a hidden wheel would keep all three.
        installWheel(layout.showsEmoteWheel)
        // The way back moves with the slot's face.
        soundBubble.setShowsReturn(false, animated: false)
        shareBubble.setShowsReturn(false, animated: false)
        applySlot()
        glassColumn.refresh(animated: false)
    }

    /// The emote wheel in the column's layer, its capsule in the column's
    /// glass — or out of both.
    private func installWheel(_ installs: Bool) {
        let rail = host.shortcutRail
        guard installs != (rail.superview === railLayer) else { return }
        host.commentSurfaces.setBandMeetsRail(installs)
        if installs {
            railLayer.addSubview(rail)
            rail.capsule.host = { [weak self] glass in self?.glassColumn.insertAccessory(glass) }
        } else {
            // The capsule takes its glass out of the column.
            rail.capsule.host = nil
            rail.removeFromSuperview()
            // The heart's "return" mode scrolled the wheel back: never shown.
            boostButton.setShowsReturn(false)
            glassColumn.setCover(nil, amount: 0)
        }
    }

    /// The post's saved state on the column's star.
    func setSaved(_ saved: Bool) {
        saveBubble.setSaved(saved)
        SnapPageFooter.installed(in: host)?.setSaved(saved)
    }

    // MARK: - The column's glide with the comments (#2326)

    /// How far the comments' opening has gone, as the in-page engagement
    /// tells it (`setCommentsEngagedProgress`): 0 at rest, 1 engaged.
    var engagementColumnShare: CGFloat = 0
    /// How far the comments sheet has taken the page's interface
    /// (`setCommentsSheetShare`): 0 at rest, 1 the sheet up.
    var sheetColumnShare: CGFloat = 0

    /// ⚠️ THE COLUMN GLIDES WITH THE COMMENTS, ON THEIR CLOCK (#2326). Its
    /// two positions:
    /// - AT REST, on the caption's line: the stations' constraints, risen by
    ///   `columnLineLift` (`applyColumnSeat`);
    /// - ENGAGED, on the composer's line (`inputRestingGap`), where the
    ///   engaged composer's stake and rail stand on the like pill and the
    ///   sound bubble (#669, #680): the same stations, shown that lift lower.
    ///
    /// Between them, the drop is the lift times how far the comments'
    /// transition has gone — the in-page engagement's progress or the sheet's
    /// share of the interface, whichever is further — so the column follows
    /// the finger, the spring and the sheet's own movement with no clock of
    /// its own: a drag that cancels takes it back with the finger.
    ///
    /// A translation of the column's glass and of the wheel's layer: the
    /// stations — and every constraint the caption, the band and the strip
    /// keep against them — stay at rest, nothing is laid out again on a
    /// frame of the transition, and the glass column's own morph is left
    /// alone. Inside an animation block (the engagement's spring), the
    /// translation animates on that block's curve.
    func applyColumnGlide() {
        let share = min(max(0, max(engagementColumnShare, sheetColumnShare)), 1)
        let drop = host.currentColumnLineLift * share
        let shift: CGAffineTransform = drop == 0 ? .identity : CGAffineTransform(translationX: 0, y: drop)
        guard glassColumn.transform != shift || railLayer.transform != shift else { return }
        glassColumn.transform = shift
        railLayer.transform = shift
        // The wheel's capsule is glass of the column's container: placed
        // again against the wheel, both moved alike.
        host.shortcutRail.capsule.layout()
    }

    /// How far the comments SHEET has taken the page's interface (#2087,
    /// #2326): 0 at rest, 1 the sheet up — the pose's `interface`, read
    /// every frame from the sheet's own movement. The column glides down to
    /// the composer's line with it, and back up as it comes back.
    func setCommentsSheetShare(_ share: CGFloat) {
        let clamped = min(max(0, share), 1)
        guard clamped != sheetColumnShare else { return }
        sheetColumnShare = clamped
        applyColumnGlide()
    }

    /// Mounts the column ABOVE this chrome in `host` (the cell's content
    /// view), so the engagement fade leaves it on screen. The buttons stay on
    /// their stations: same frames, by construction.
    func installActionColumn(in host: UIView) {
        mountColumn(in: host)
    }

    private func mountColumn(in host: UIView) {
        columnHost = host
        columnLayer.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(columnLayer)
        let constraints = [
            columnLayer.leadingAnchor.constraint(equalTo: self.host.leadingAnchor),
            columnLayer.trailingAnchor.constraint(equalTo: self.host.trailingAnchor),
            columnLayer.topAnchor.constraint(equalTo: self.host.topAnchor),
            columnLayer.bottomAnchor.constraint(equalTo: self.host.bottomAnchor),
        ]
        NSLayoutConstraint.activate(constraints)
    }

    /// The glass column's items (#1872); share and save on the default
    /// layout (#2651).
    enum ColumnItem {
        static let like = "like"
        static let sound = "sound"
        static let share = "share"
        static let save = "save"
    }

    /// Where the column's items stand: on their stations, each a bubble of
    /// its own.
    func columnSlots() -> [[SnapGlassColumn.Slot]] {
        func slot(_ id: String, _ item: UIView, _ station: UIView) -> SnapGlassColumn.Slot? {
            guard !item.isHidden, station.bounds.width > 0 else { return nil }
            // Into the column's layer, which the glass fills: the glass's own
            // glide (#2326) is not undone by the conversion.
            return SnapGlassColumn.Slot(id: id, frame: station.convert(station.bounds, to: columnLayer))
        }
        let sound = slot(ColumnItem.sound, soundBubble, host.soundStation).map { place in
            guard soundStandsBare else { return place }
            return SnapGlassColumn.Slot(id: place.id, frame: Self.bareSoundFrame(station: place.frame))
        }
        if shownLayout == .authorOnTop {
            // ♥, then ☆ over Share in ONE bubble (#2651): one shape, two slots.
            let stations = pairStations
            return [
                [slot(ColumnItem.like, boostButton, stations.like)].compactMap { $0 },
                [slot(ColumnItem.save, saveBubble, stations.save), slot(ColumnItem.share, shareBubble, stations.share)]
                    .compactMap { $0 },
                [sound].compactMap { $0 },
            ].filter { !$0.isEmpty }
        }
        return [
            slot(ColumnItem.like, boostButton, host.boostStation),
            sound,
        ].compactMap { $0.map { [$0] } }
    }

    /// Shows or hides the column — the like (boost) pill and the sound
    /// bubble — for a post the viewer may still act on (#1409). Its own
    /// switch, not the flight's hold (`setColumnHeld`, an alpha): a post
    /// that turned unavailable keeps it down whatever the flight does.
    func setActionColumnShown(_ shown: Bool) {
        columnLayer.isHidden = !shown
    }

    /// Hides the column with the page while a flight covers it — the
    /// replica carries its own. Unlike the chrome's own hold, released into
    /// the engaged state too: the column belongs to both.
    func setColumnHeld(_ held: Bool) {
        columnLayer.alpha = held ? 0 : 1
    }

    /// The column's ink: dark glass and white ink on a media page — in
    /// BOTH layouts, the comments' included (the owner, on a device: the
    /// column stays dark) — and a text page's own theme.
    func applyColumnStyle() {
        let style: UIUserInterfaceStyle = host.hasMedia ? .dark : .unspecified
        columnLayer.overrideUserInterfaceStyle = style
        // ⚠️ AND ON EACH ITEM (#1872): a glass's content takes the ink the
        // glass picks over what is behind it, and the column's ink is the
        // page's choice — white over media, whatever the picture.
        for item in [boostButton as UIView, soundBubble, shareBubble, saveBubble] {
            item.overrideUserInterfaceStyle = style
        }
        // Over the video the column's glyphs fill (#2777, `SymbolRole.overMedia`).
        boostButton.isOverMedia = host.hasMedia
        saveBubble.isOverMedia = host.hasMedia
        for bubble in [soundBubble, shareBubble] { bubble.glyphRole = host.hasMedia ? .overMedia : .control }
    }

    /// The column for the post the chrome configures (`SnapChromeView.configure`).
    func configure(with model: FeedItemDisplayModel) {
        // THE BOOST ANCHOR IS FORMAT-SCOPED, NOT STATE-SCOPED — the rule the
        // compose "+" that held this slot established. Every media page owns
        // it from its first frame; its predecessor used to mirror the
        // ticker's hidden state (`updateCommentStreams`), which meant it
        // vanished on every page the band declined to animate: zero-comment
        // posts, the sparse seed, and any page at all under Reduce Motion —
        // the anchor disappearing where it was most useful.
        //
        // Text-only pages keep it hidden. Their engagement is a permanent
        // resting state with its own composer bar, and that bar carries its
        // OWN boost button — so the anchor here would be a second spend
        // control for one post; setting it here rather than leaving the
        // engagement's fade to swallow it also kills the flash it used to
        // make in the frames before that engagement mounts.
        //
        // Owned by `configure` (static chrome, like the rail's emotes), so
        // it needs no stream to appear and the flight replica — which never
        // receives one — draws the identical corner.
        // ⚠️ THE LIKE PILL IS ALWAYS THERE (#1713, the owner): no post hides
        // its likes. On every page (#695) — but a text page's is its card's
        // (#2704, `likeInCard`).
        boostButton.isHidden = likePillHidden
        // The badge's count, from what the card knew; the screen then pushes
        // the post's live one (`setPostLikeCount`).
        postLikeCount = model.likeCount
        applyLikeBadge(animated: false)
        // A media page wears the screen's column, a text page the classic.
        applyLayout()
        applySoundVisibility()
    }

    /// The column for the next post (`SnapChromeView.reset`, cell reuse).
    func reset() {
        boostButton.isHidden = true
        boostButton.setSpentTotal(0)
        postLikeCount = nil
        applyLikeBadge(animated: false)
        soundFace = nil
        setSoundShowsReturn(false, animated: false)
        soundBubble.setFace(nil, pipeline: nil)
        soundBubble.setSharesPost(false)
        soundBubble.isHidden = true
        shareBubble.setShowsReturn(false, animated: false)
        shareBubble.isHidden = true
        saveBubble.setSaved(false)
        saveBubble.isHidden = true
        slotSharesPost = false
        // Back to the unwired default (every amount, nothing undoable) — the
        // next configure pushes the real context.
        boostButton.setWalletContext(balance: .max, undoableAmount: 0)
    }

    /// The viewer's cumulative spend on the represented post — turns the like
    /// heart red (#668); the count moves through the store
    /// (`setPostLikeCount`). Owned by the cell's configurator (the chrome has
    /// no wallet); reset to 0 with the rest of the post state on reuse.
    /// `animated` is kept for the callers' stake and undo theatre.
    func setBoostTotal(_ total: Int, animated: Bool = false) {
        boostButton.setSpentTotal(total)
        SnapPageFooter.installed(in: host)?.setStaked(total > 0)
        applyLikeBadge(animated: animated)
    }

    /// The post's live like count (#896) — the app's `EntityStore`, where
    /// the viewer's stakes already are (`WalletStakeLikes`).
    func setPostLikeCount(_ count: Int64?) {
        guard count != postLikeCount else { return }
        postLikeCount = count
        applyLikeBadge(animated: false)
    }



    /// The badge's count: the post's, the viewer's stake included (product
    /// decision 2026-10-08) — and included ONCE, by the store the count
    /// comes from (`WalletStakeLikes`, #896). Adding the stake here counted a
    /// committed stake twice (the server's count already holds it), and the
    /// card the post opened from showed another number.
    private func applyLikeBadge(animated: Bool) {
        // Drawn by the pill itself, under its heart (#692) — and by the emote
        // variant's heart in its stead (#2651).
        boostButton.setLikeCount(postLikeCount)
        SnapPageFooter.installed(in: host)?.setLikeCount(postLikeCount)
    }

    /// The anchor's wallet context: what the balance can still afford and
    /// how much of this post's spend is session-undoable — the menu's live
    /// contents derive from it; the pill stays live whatever it says (#2554).
    func setBoostContext(balance: Int, undoable: Int, stakeShots: Int = 0) {
        boostButton.setWalletContext(balance: balance, undoableAmount: undoable, stakeShots: stakeShots)
    }

    /// A like costs a point, or is free (#3095): the pill then raises no
    /// stake menu.
    func setChargesLikes(_ charges: Bool) { boostButton.chargesLikes = charges }
}
