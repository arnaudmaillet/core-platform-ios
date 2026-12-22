import DesignSystem
import UIKit

/// The rail growing into the full panel (#3078), in Telegram's order, on
/// the preview's one spring (#3088, `ReactionPace`; `ReactionPanelGrowth`
/// has the rest of the measures):
///
/// - **The card is the emote keyboard's panel** (`EmotePickerView`,
///   embedded), on the rail's own platter (`ReactionPanelCard`), the
///   screen's width (#3086); its first section is the post's reactions with
///   their counts — THE RAIL'S ROW, the same emotes in the same order, ❤️
///   first, scrolling sideways as the rail's does (`leadingRow`) — then the
///   keyboard's sections.
/// - **The rail's emotes stay in place**: the panel's first row is drawn by
///   the same slots on the same lines, scrolled as far as the rail's row
///   was; at the threshold the card takes the capsule's place in one frame
///   (`ReactionRailView.yieldToPanel`), and grows from it — up over the
///   section title, down over the rows, then up if its bottom would pass the
///   bottom safe area (`cardFrame`).
/// - **One share** (`panelShare`, 0 the rail, 1 grown): the card's frame,
///   the panel's place in it and the preview making room (#3086,
///   `ReactionPreviewLayout.abovePanel`) follow it frame by frame, so the
///   swipe down closes the panel in step with the finger (#3088, `+Back`)
///   and the same frames run backward: the card's top edge comes down onto
///   the rail, which takes the row back.
/// - **Reduce Motion**: no growth; the rail cross-fades into the panel.
extension ReactionRailOverlay {
    /// The two ends of the panel's growth, in the overlay's space.
    struct PanelPose {
        /// The card on the rail's capsule, and grown.
        var from: CGRect
        let to: CGRect
        /// Where the panel's top stands for its first row to lie on the
        /// rail's emotes (the card's start).
        var pickerTop: CGFloat
        /// The panel's first row's top in the panel.
        let rowOffset: CGFloat
        /// The preview on the rail, and out of the card's way.
        var previewFrom: CGRect?
        let previewTo: CGRect?
        /// How far the first row is scrolled: the rail's, handed back to it
        /// when the panel closes (#3088).
        var rowScroll: CGFloat
    }

    /// Opens the full panel: the chevron's tap (in one go), the pull past
    /// its threshold, VoiceOver's "All emotes".
    public func expand() { expand(fromPull: false) }

    func expand(fromPull: Bool) {
        guard isPresented, !isClosing, !isExpanded, showsExpandButton, backSwipe == nil,
              let window = host.window else { return }
        stretchBack.stop()
        stopFollowingFinger()
        pullBase = nil
        dragMode = nil
        let card = preparePanel()
        let capsule = rail.convert(rail.capsuleFrame, to: host)
        let row = CGRect(
            x: capsule.minX, y: capsule.minY + rail.stretch / 2, width: capsule.width, height: rail.layout.size.height
        )
        let height = heights.height(screenSize: window.screen.bounds.size, bottomInset: window.safeAreaInsets.bottom)
        card.pickerSize = CGSize(width: capsule.width, height: height)
        card.pickerOffset = .zero
        card.frame = CGRect(origin: capsule.origin, size: card.pickerSize)
        card.alpha = 1
        card.cornerRadius = rail.layout.cornerRadius
        host.insertSubview(card, aboveSubview: rail)
        host.card = card
        let rowOffset = settledRowOffset(in: card)
        let final = ReactionPanelGrowth.cardFrame(
            row: row, rowOffset: rowOffset, height: height, in: host.bounds,
            safeTop: window.safeAreaInsets.top, safeBottom: window.safeAreaInsets.bottom
        )
        card.pickerSize = final.size
        card.layoutIfNeeded()
        let previewFrom = previewUp
        panelPose = PanelPose(
            from: motionReduced ? final : capsule, to: final, pickerTop: row.minY - rowOffset, rowOffset: rowOffset,
            previewFrom: previewFrom, previewTo: previewFrame(abovePanel: final), rowScroll: rail.rowOffset
        )
        card.picker.setLeadingRowOffset(rail.rowOffset)
        isExpanded = true
        panelShare.set(0)
        if !motionReduced {
            if let ghost = rail.expandBubble.snapshotView(afterScreenUpdates: false) {
                let frame = rail.expandBubble.convert(rail.expandBubble.bounds, to: card.picker)
                card.fadeOut(ghost, at: frame, duration: ReactionPanelGrowth.chevronFade)
            }
            let shown = rail.convert(rail.rowViewport, to: card.picker)
            rail.yieldToPanel()
            card.playEntrance(railShown: shown)
        }
        panelShare.run(to: 1, duration: ReactionPace.open)
        if fromPull { Haptics.play(.armed) }
        let first = card.picker.collectionView.cellForItem(at: IndexPath(item: 0, section: 0))
        UIAccessibility.post(notification: .screenChanged, argument: first ?? card.picker)
        #if DEBUG
        debugExpansions += 1
        #endif
    }

    /// The panel's first row's top, in the panel's space, laid out at the
    /// card's size with its grid at the top.
    private func settledRowOffset(in card: ReactionPanelCard) -> CGFloat {
        card.layoutIfNeeded()
        let grid = card.picker.collectionView
        card.picker.layoutIfNeeded()
        grid.setContentOffset(CGPoint(x: 0, y: -grid.adjustedContentInset.top), animated: false)
        grid.layoutIfNeeded()
        return card.picker.frameOfItem(at: IndexPath(item: 0, section: 0))?.minY ?? 0
    }

    /// The card and the tail as `panelShare` says, `shown` the rail's
    /// share of the presence: the card grows from the capsule (its first
    /// row on the rail's emotes) to its frame; the tail fades as it does.
    /// Reduce Motion: the card where it ends, cross-fading with the rail.
    func renderPanel(shown: CGFloat) {
        guard isExpanded, let card, let pose = panelPose else {
            rail.alpha = shown
            return
        }
        let share = panelShare.value
        guard !motionReduced else {
            rail.alpha = shown * (1 - share)
            card.alpha = shown * share
            if card.frame != pose.to {
                card.frame = pose.to
                card.pickerOffset = .zero
                card.layoutIfNeeded()
            }
            return
        }
        rail.alpha = shown * (1 - ReactionPresence.ramp(share / ReactionPanelGrowth.tailFadeShare))
        card.alpha = shown
        let frame = ReactionPresence.mix(pose.from, pose.to, share)
        let top = pose.pickerTop + (pose.to.minY - pose.pickerTop) * share
        card.frame = frame
        card.pickerOffset = CGPoint(x: 0, y: top - frame.minY)
        card.layoutIfNeeded()
    }

    /// The panel's way back to the rail starts from the rail at rest: no
    /// stretch, the preview where it rests, the card onto the rest capsule.
    func prepareCollapse() {
        guard var pose = panelPose else { return }
        rail.setStretch(0)
        layoutRail(dropped: 0)
        let capsule = rail.convert(rail.capsuleFrame, to: host)
        pose.from = motionReduced ? pose.to : capsule
        pose.pickerTop = capsule.minY - pose.rowOffset
        pose.previewFrom = previewRest
        // The row as the viewer left it, scrolled or not.
        if let card { pose.rowScroll = max(0, card.picker.leadingRowOffset) }
        panelPose = pose
    }

    /// The panel closes back into the rail (a swipe down's release, the
    /// grid pulled down from its top), at `velocity`.
    func collapsePanel(velocity: CGFloat? = nil) {
        guard isPresented, !isClosing, isExpanded else { return }
        prepareCollapse()
        panelShare.run(to: 0, duration: ReactionPace.close, velocity: velocity) { [weak self] in
            self?.panelClosed()
        }
    }

    /// The card has come down onto the rail: the rail takes its row back,
    /// scrolled as far — `rowScroll`, the scroll the pose holds, never read
    /// off the panel's row as it closes (#3088: read there, a row UIKit had
    /// moved on the way handed the rail the wrong scroll, ❤️ 2 pt from the
    /// end on the device) — and the card goes.
    func panelClosed() {
        guard isExpanded, let pose = panelPose else { return }
        let offset = pose.rowScroll
        isExpanded = false
        putCardAway()
        rail.reclaimFromPanel(animated: true)
        rail.setRowOffset(offset)
        render()
    }

    // MARK: - The panel

    /// Gets the panel ready a moment after the rail opens (its unfurl
    /// settled), so a pull finds it built and filled.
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
            let picker = EmotePickerView(
                engine: engine, embedding: EmotePanelEmbedding(rail: layout, leadingTitle: Self.panelTitle)
            )
            picker.onPick = { [weak self] emote, indexPath in self?.pick(emote, at: indexPath) }
            // Pulled down past its top in a scroll that began lower: the
            // panel closes back into the rail (#3088).
            picker.onPullDownAtTop = { [weak self] in self?.collapsePanel() }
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
        guard isPresented, isExpanded, !isClosing, backSwipe == nil, let card else { return }
        let mine = togglesReactions ? card.picker.leadingIndexPath(of: emote) : nil
        let path = card.picker.leadingLikeIndexPath(of: emote) ?? mine ?? indexPath
        guard let item = card.picker.react(at: path, reducesMotion: reducesMotion(), toggles: togglesReactions) else {
            return
        }
        if !item.isLike { recents.record(emote) }
        reacted(item)
    }

    /// The panel off the window once closed, whole for the next opening.
    func putCardAway() {
        guard let card else { return }
        card.layer.removeAllAnimations()
        card.removeFromSuperview()
        card.alpha = 1
        host.card = nil
        panelPose = nil
        panelShare.set(0)
    }

    #if DEBUG
    /// The panel on show (nil before the first pull). Tests, the demo.
    public var debugPanel: EmotePickerView? { isExpanded ? card?.picker : nil }
    /// The card grown, in the window's space. Tests.
    public var debugPanelFrame: CGRect? { isExpanded ? panelPose?.to : nil }
    /// The card where it stands now. Tests.
    public var debugPanelCurrentFrame: CGRect? { isExpanded ? card?.frame : nil }
    /// A tap on the panel's tile at `indexPath`, as a finger's. Tests, the demo.
    public func debugPick(at indexPath: IndexPath) {
        guard let picker = debugPanel else { return }
        picker.collectionView(picker.collectionView, didSelectItemAt: indexPath)
    }
    #endif
}
