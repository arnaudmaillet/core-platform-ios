import DesignSystem
import UIKit

/// The rail growing into the library (#3078, #3215, #3216):
///
/// - **The card is the emote keyboard's panel** (`EmotePickerView`,
///   embedded; `ReactionPanelCard`), the screen's width (#3086); its first
///   section is the post's reactions with their counts — THE RAIL'S ROW, the
///   same emotes in the same order, ❤️ first, scrolling sideways as the rail's
///   does (`leadingRow`) — then the keyboard's sections.
/// - **The bubble grows as `panelShare` says** (`growBubble`): under the finger, on
///   the pace's spring at its lift or the arrow's tap; what it holds goes with
///   its edges (`layoutStage`).
/// - **The rail's emotes become the first row**: drawn by the same slots, on the
///   same lines, scrolled as far; the card takes the rail's place in one frame
///   (`ReactionRailView.yieldToPanel`).
/// - **The arrow is over both**, one view: only its place and its fold change.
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
        if isExpanded, (panelShare.target ?? grown) == 1 { foldPanel() } else { expand() }
    }

    /// The card in the rail's place, its first row on the rail's emotes.
    func mountPanel() {
        guard let placement, !isExpanded else { return }
        // A tap opened it: the press's finger drives nothing more.
        if drag == nil { stopFollowingFinger() }
        hideHint()
        let card = preparePanel()
        card.frame = CGRect(origin: .zero, size: placement.panel.size)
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
        rail.yieldToPanel()
        UIView.performWithoutAnimation { layoutStage() }
        // Once the card is posed: the first pose lays the grid out, which
        // puts the row back at its start.
        card.picker.setLeadingRowOffset(rowScroll)
        #if DEBUG
        debugExpansions += 1
        #endif
    }

    /// On to the library, at `velocity` (its own speed when nil).
    func growPanel(velocity: CGFloat? = nil) {
        card?.isFolding = false
        sendPanel(to: 1, for: ReactionPace.open, bounce: ReactionPace.bounce, velocity: velocity)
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

    /// The card filling the bubble, its panel where `grown` says.
    func poseCard() {
        guard isExpanded, let card, let growth else { return }
        card.pose(growth, share: grown, body: host.bounds)
    }

    /// The arrow in the bubble's bottom corner: at the rail's end, or beside the
    /// categories.
    func poseArrow() {
        guard showsExpandButton, let growth, let placement else { return }
        let whole = growth.card(grown)
        arrow.frame = growth.arrow(grown).offsetBy(dx: host.bounds.maxX - whole.maxX, dy: host.bounds.maxY - whole.maxY)
        arrow.apex = ReactionPanelGrowth.arrowFold(grown) * -placement.direction.sign
        let column = rail.layout.expandColumn
        // On the rail, its whole column; in the library, a little round it.
        let inset = growth.railRadius - ReactionRailLayout.expandSide / 2
        arrow.touchOutsets = grown < 0.5
            ? UIEdgeInsets(
                top: inset + 4, left: max(0, column.width - inset - ReactionRailLayout.expandSide),
                bottom: inset + 4, right: inset + 4
            )
            : UIEdgeInsets(top: 4, left: 4, bottom: 8, right: 8)
        arrow.button.accessibilityLabel = grown < 0.5 ? "All emotes" : "Back to reactions"
    }

    /// The way back starts: the row as the viewer left it, and a scrolled
    /// grid back at its top under a still of itself.
    func beginFold() {
        hideHint()
        guard let card else { return }
        if let offset = card.picker.shownLeadingRowOffset { rowScroll = max(0, offset) }
        card.beginFold(rowScroll: rowScroll)
    }

    /// The library folds back into the rail, at `velocity`.
    func foldPanel(velocity: CGFloat? = nil) {
        guard isPresented, !isClosing, isExpanded else { return }
        beginFold()
        card?.isFolding = true
        sendPanel(to: 0, for: ReactionPace.fold, velocity: velocity) { [weak self] in self?.panelClosed() }
    }

    /// The bubble on to the library (1) or the rail (0). Reduce Motion: there at
    /// once, one fading into the other.
    private func sendPanel(
        to share: CGFloat, for duration: TimeInterval, bounce: CGFloat = 0, velocity: CGFloat?,
        then done: (() -> Void)? = nil
    ) {
        guard motionReduced else {
            return panelShare.run(to: share, duration: duration, bounce: bounce, velocity: velocity, completion: done)
        }
        UIView.transition(
            with: host, duration: MotionPace.duration(of: .surface, share == 1 ? .arriving : .leaving),
            options: [.transitionCrossDissolve, .allowUserInteraction]
        ) {
            self.panelShare.set(share)
            done?()
        }
    }

    /// The card is back on the rail, which takes its row back, scrolled as
    /// far — `rowScroll`, never read off the panel's row as it closes (#3088:
    /// read there, a row UIKit had moved on the way handed the rail the wrong
    /// scroll, ❤️ 2 pt from the end on the device).
    func panelClosed() {
        guard isExpanded else { return }
        // At the rail's size first: put away, the card no longer moves the bubble.
        panelShare.set(0)
        isExpanded = false
        putCardAway()
        rail.setRowOffset(rowScroll)
        layoutStage()
        UIAccessibility.post(notification: .layoutChanged, argument: rail.accessibilityElements?.first)
    }

    // MARK: - The panel

    /// Gets the panel ready a moment after the rail opens (its opening
    /// settled), so a drag finds it built and filled.
    func schedulePanelPreparation() {
        panelPreparation?.cancel()
        panelPreparation = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(ReactionPace.open + 0.1))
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
            picker.repeatActions = { [weak self] in self?.repeatActions(of: $0) ?? [] }
            picker.onPick = { [weak self] emote, indexPath in self?.pick(emote, at: indexPath) }
            // Pulled past its end in a scroll that began in the grid: the
            // library folds back into the rail (#3088).
            picker.onPullPastEnd = { [weak self] in self?.foldPanel() }
            card = ReactionPanelCard(picker: picker)
            self.card = card
        }
        // Before the tiles are made, then on those the last opening left.
        card.picker.given = given
        card.picker.reload(recents: recents.emotes(in: engine.catalog), leading: leadingRow())
        if onTap != nil { card.picker.show(given, animated: false) }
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
    /// and no recent is kept. Where a post takes several, a tap is the rail's.
    private func pick(_ emote: Emote, at indexPath: IndexPath) {
        guard isPresented, isExpanded, !isClosing, drag == nil, let card else { return }
        if let onTap { return tap(emote, on: card.picker.tile(at: indexPath), onTap) }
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
        host.card = nil
        rail.reclaimFromPanel()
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
    /// The card where it stands now, in the window's space. Tests.
    public var debugPanelCurrentFrame: CGRect? { isExpanded ? card.map { $0.convert($0.bounds, to: nil) } : nil }
    /// A tap on the panel's tile at `indexPath`, as a finger's. Tests, the demo.
    public func debugPick(at indexPath: IndexPath) {
        guard let picker = debugPanel else { return }
        picker.collectionView(picker.collectionView, didSelectItemAt: indexPath)
    }
    #endif
}
