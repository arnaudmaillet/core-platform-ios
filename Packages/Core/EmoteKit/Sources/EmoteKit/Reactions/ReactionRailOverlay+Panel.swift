import DesignSystem
import UIKit

/// The rail growing into the library (#3078, #3215; `ReactionPanelGrowth`):
///
/// - **The card is the emote keyboard's panel** (`EmotePickerView`,
///   embedded), on the rail's own platter (`ReactionPanelCard`), the
///   screen's width (#3086); its first section is the post's reactions with
///   their counts — THE RAIL'S ROW, the same emotes in the same order, ❤️
///   first, scrolling sideways as the rail's does (`leadingRow`) — then the
///   keyboard's sections.
/// - **The rail's emotes become that row**: drawn by the same slots, on the
///   same lines, scrolled as far; the card takes the capsule's place in one
///   frame (`ReactionRailView.yieldToPanel`).
/// - **One share** (`panelShare`, 0 the rail, 1 grown) places everything, so
///   a finger drives it both ways (`+Drag`), and so do the springs.
/// - **The arrow is over both**, one view: only its place and its fold change
///   (`renderArrow`).
/// - **Reduce Motion**: no growth; the rail cross-fades into the library, and
///   the arrow fades out at one place and in at the other, turned over.
extension ReactionRailOverlay {
    /// Opens the library in one go: the arrow's tap, VoiceOver's "All
    /// emotes".
    public func expand() {
        guard isPresented, !isClosing, showsExpandButton, drag == nil, placement != nil else { return }
        if !isExpanded { mountPanel() }
        growPanel()
    }

    /// The arrow, one door both ways.
    func arrowTapped() {
        guard isPresented, !isClosing, drag == nil else { return }
        if isExpanded, (panelShare.target ?? panelShare.value) == 1 { foldPanel() } else { expand() }
    }

    /// The card in the rail's place, its first row on the rail's emotes.
    func mountPanel() {
        guard let placement, !isExpanded else { return }
        stopFollowingFingerUnlessDragging()
        let card = preparePanel()
        card.alpha = 1
        card.frame = placement.panel
        card.picker.frame = CGRect(origin: .zero, size: placement.panel.size)
        host.insertSubview(card, aboveSubview: rail)
        host.card = card
        card.picker.pullEdge = placement.direction == .up ? .top : .bottom
        card.picker.showBar(false, animated: false)
        growth = ReactionPanelGrowth(
            rail: placement.rail, panel: placement.panel, railRadius: rail.layout.cornerRadius,
            rowOffset: settledRowOffset(in: card), titleTop: card.picker.leadingTitleTop ?? 0
        )
        rowScroll = rail.rowOffset
        isExpanded = true
        if !motionReduced { rail.yieldToPanel() }
        panelShare.set(0)
        // Once the card is posed: the first pose lays the grid out, which
        // puts the row back at its start.
        card.picker.setLeadingRowOffset(rowScroll)
        #if DEBUG
        debugExpansions += 1
        #endif
    }

    /// A tap opened it: the press's finger, if still down, drives nothing
    /// more.
    private func stopFollowingFingerUnlessDragging() {
        if drag == nil { stopFollowingFinger() }
    }

    /// On to the library, at `velocity` (its own speed when nil).
    func growPanel(velocity: CGFloat? = nil) {
        card?.isFolding = false
        panelShare.run(to: 1, duration: ReactionPace.open, velocity: velocity)
        let first = card?.picker.collectionView.cellForItem(at: IndexPath(item: 0, section: 0))
        UIAccessibility.post(notification: .screenChanged, argument: first ?? card?.picker)
    }

    /// The panel's first row's top, in the panel's space, laid out at the
    /// card's size with its grid at the top.
    private func settledRowOffset(in card: ReactionPanelCard) -> CGFloat {
        card.layoutIfNeeded()
        card.picker.layoutIfNeeded()
        card.picker.scrollToTop()
        return card.picker.frameOfItem(at: IndexPath(item: 0, section: 0))?.minY ?? 0
    }

    /// The card as `panelShare` says, `shown` the rail's share of the
    /// presence. Reduce Motion: the card where it ends, cross-fading.
    func renderPanel(shown: CGFloat, slid: CGFloat) {
        guard isExpanded, let card, let growth else {
            rail.alpha = shown
            return
        }
        let share = panelShare.value
        rail.alpha = motionReduced ? shown * (1 - share) : shown
        card.alpha = motionReduced ? shown * share : shown
        card.pose(growth, share: motionReduced ? 1 : share, slid: slid)
    }

    /// The arrow over the rail's end or beside the categories, folded as far
    /// as the library has grown.
    func renderArrow(_ placement: RailPlacement, shown: CGFloat, slid: CGFloat) {
        guard showsExpandButton, let growth else { return }
        let share = isExpanded ? panelShare.value : 0
        // Reduce Motion: at one end or the other, never between.
        let place = motionReduced ? (share < 0.5 ? 0 : 1) : share
        arrow.frame = growth.arrow(place).offsetBy(dx: 0, dy: slid)
        arrow.apex = ReactionPanelGrowth.arrowFold(place) * -placement.direction.sign
        arrow.alpha = motionReduced ? shown * abs(1 - 2 * share) : shown
        let column = rail.layout.expandColumn
        // On the rail, its whole column; in the library, a little round it.
        let inset = growth.railRadius - ReactionRailLayout.expandSide / 2
        arrow.touchOutsets = place < 0.5
            ? UIEdgeInsets(
                top: inset + 4, left: max(0, column.width - inset - ReactionRailLayout.expandSide),
                bottom: inset + 4, right: inset + 4
            )
            : UIEdgeInsets(top: 4, left: 4, bottom: 8, right: 8)
        arrow.button.accessibilityLabel = place < 0.5 ? "All emotes" : "Back to reactions"
    }

    /// The way back starts: the row as the viewer left it, and a scrolled
    /// grid back at its top under a still of itself.
    func beginFold() {
        guard let card else { return }
        if let offset = card.picker.shownLeadingRowOffset { rowScroll = max(0, offset) }
        card.beginFold(rowScroll: rowScroll)
    }

    /// The library folds back into the rail, at `velocity`.
    func foldPanel(velocity: CGFloat? = nil) {
        guard isPresented, !isClosing, isExpanded else { return }
        beginFold()
        card?.isFolding = true
        panelShare.run(to: 0, duration: ReactionPace.close, velocity: velocity) { [weak self] in
            self?.panelClosed()
        }
    }

    /// The card is back on the rail, which takes its row back, scrolled as
    /// far — `rowScroll`, never read off the panel's row as it closes (#3088:
    /// read there, a row UIKit had moved on the way handed the rail the wrong
    /// scroll, ❤️ 2 pt from the end on the device).
    func panelClosed() {
        guard isExpanded else { return }
        isExpanded = false
        putCardAway()
        rail.setRowOffset(rowScroll)
        render()
        UIAccessibility.post(notification: .layoutChanged, argument: rail.accessibilityElements?.first)
    }

    // MARK: - The panel

    /// Gets the panel ready a moment after the rail opens (its unfurl
    /// settled), so a drag finds it built and filled.
    func schedulePanelPreparation() {
        panelPreparation?.cancel()
        panelPreparation = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard let self, !Task.isCancelled, self.isPresented, !self.isExpanded else { return }
            self.preparePanel()
        }
    }

    /// The card, built for the rail's cut (a new one when the rail's cut
    /// changed), filled with the post's reactions and the viewer's recents.
    @discardableResult
    func preparePanel() -> ReactionPanelCard {
        let layout = rail.layout
        let card: ReactionPanelCard
        if let kept = self.card, kept.picker.embedding?.rail.sharesCut(with: layout) == true {
            card = kept
        } else {
            self.card?.removeFromSuperview()
            let margin = ReactionPanelGrowth.barMargin
            // The bar, then the arrow's bubble, the same margin all round.
            let bar = NSDirectionalEdgeInsets(
                top: 0, leading: margin, bottom: margin, trailing: 2 * margin + ReactionPanelGrowth.barHeight
            )
            let picker = EmotePickerView(
                engine: engine,
                embedding: EmotePanelEmbedding(rail: layout, leadingTitle: Self.panelTitle, barInset: bar)
            )
            picker.onPick = { [weak self] emote, indexPath in self?.pick(emote, at: indexPath) }
            // Pulled past its end in a scroll that began in the grid: the
            // library folds back into the rail (#3088).
            picker.onPullPastEnd = { [weak self] in self?.foldPanel() }
            card = ReactionPanelCard(picker: picker)
            self.card = card
        }
        card.picker.reload(recents: recents.emotes(in: engine.catalog), leading: leadingRow())
        return card
    }

    /// The emotes a fresh panel shows before any scroll: its first section
    /// and about five rows of the next (a keyboard's height of 44 pt rows).
    static let firstScreenEmotes = 48

    /// The art of the panel's first screen, asked for urgently the moment
    /// the rail opens: the long press said a reaction is coming, and
    /// Telegram's panel opens on drawn emotes. Filmed asking only once the
    /// panel was built (0.35 s in), its first row's eighth emote was still a
    /// skeleton at the growth; asked at the opening, the first row and the
    /// recents land drawn (the house stickers' animated sheets bake longer).
    func warmPanelArt() {
        let leading = leadingRow().map(\.emote)
        let sections = EmoteComposing.sections(catalog: engine.catalog, recents: recents.emotes(in: engine.catalog))
        let firstScreen = (leading + sections.flatMap(\.emotes)).prefix(Self.firstScreenEmotes)
        panelPrefetch.warm(firstScreen.map(\.insertionText), pixelSide: EmoteTileView.pixelSide, urgent: true)
    }

    /// The panel's first row (#3086): the rail's row as it stands — ❤️,
    /// the page's like, first, then every counted emote, then the fillers —
    /// the same emotes in the same order, the rail's taps counted.
    public func leadingRow() -> [ReactionRailItem] { rail.items }

    /// A tap in the panel reacts as a tap on the rail does: its count one
    /// more (the post's section), the pop and a tick, remembered among the
    /// recents, then the close. ❤️, wherever the panel shows it, is the
    /// page's like (the owner, 2026-12-21): the first row's ❤️ takes the tap,
    /// and no recent is kept.
    private func pick(_ emote: Emote, at indexPath: IndexPath) {
        guard isPresented, isExpanded, !isClosing, drag == nil, let card else { return }
        let mine = togglesReactions ? card.picker.leadingIndexPath(of: emote) : nil
        let path = card.picker.leadingLikeIndexPath(of: emote) ?? mine ?? indexPath
        guard let item = card.picker.react(at: path, reducesMotion: reducesMotion(), toggles: togglesReactions) else {
            return
        }
        if !item.isLike { recents.record(emote) }
        reacted(item)
    }

    /// The panel off the window once closed, whole for the next opening, the
    /// rail drawing its row again.
    func putCardAway() {
        guard let card, card.superview != nil else { return }
        card.endFold(restoring: false)
        card.isFolding = false
        card.removeFromSuperview()
        card.alpha = 1
        host.card = nil
        rail.reclaimFromPanel()
        panelShare.stop()
        panelShare.set(0)
    }

    #if DEBUG
    /// The grid scrolled, as a finger would. The demo.
    public func debugScrollPanel(by offset: CGFloat) {
        guard let grid = card?.picker.collectionView else { return }
        grid.setContentOffset(CGPoint(x: 0, y: grid.contentOffset.y + offset), animated: true)
    }

    /// The panel on show (nil on the rail). Tests, the demo.
    public var debugPanel: EmotePickerView? { isExpanded ? card?.picker : nil }
    /// The card grown, in the window's space. Tests.
    public var debugPanelFrame: CGRect? { isExpanded ? placement?.panel : nil }
    /// The card where it stands now. Tests.
    public var debugPanelCurrentFrame: CGRect? { isExpanded ? card?.frame : nil }
    /// A tap on the panel's tile at `indexPath`, as a finger's. Tests, the demo.
    public func debugPick(at indexPath: IndexPath) {
        guard let picker = debugPanel else { return }
        picker.collectionView(picker.collectionView, didSelectItemAt: indexPath)
    }
    #endif
}
