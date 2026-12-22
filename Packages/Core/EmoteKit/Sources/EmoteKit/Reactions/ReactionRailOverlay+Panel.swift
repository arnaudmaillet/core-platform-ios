import DesignSystem
import UIKit

/// The rail growing into the full panel (#3078), in Telegram's order and on
/// its spring (`ReactionPanelGrowth` has the measures):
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
/// - **The preview makes room** (#3086), on the card's spring: where it
///   rested if it clears the card, else shrunk onto it
///   (`ReactionPreviewLayout.abovePanel`), as Telegram moves its message.
/// - **Reduce Motion**: no growth; the rail cross-fades into the panel.
extension ReactionRailOverlay {
    /// Opens the full panel: the chevron's tap (in one go), the pull past
    /// its threshold, VoiceOver's "All emotes".
    public func expand() { expand(fromPull: false) }

    func expand(fromPull: Bool) {
        guard isPresented, !isClosing, !isExpanded, showsExpandButton, let window = host.window else { return }
        isExpanded = true
        springBack.stop()
        stopFollowingFinger()
        pullBase = nil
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
        card.picker.setLeadingRowOffset(rail.rowOffset)
        if reducesMotion() {
            crossFade(card, to: final)
        } else {
            grow(card, from: capsule, keeping: row.minY - rowOffset, to: final)
        }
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

    /// The card grows from the stretched capsule (`from`) to `final`, the
    /// panel's first row starting on the rail's emotes (`keeping`: where the
    /// panel's top then stands, window space).
    private func grow(_ card: ReactionPanelCard, from capsule: CGRect, keeping pickerTop: CGFloat, to final: CGRect) {
        card.frame = capsule
        card.pickerOffset = CGPoint(x: 0, y: pickerTop - capsule.minY)
        card.layoutIfNeeded()
        let startShadow = card.layer.shadowPath
        if let ghost = rail.expandButton.snapshotView(afterScreenUpdates: false) {
            let frame = rail.expandButton.convert(rail.expandButton.bounds, to: card.picker)
            card.fadeOut(ghost, at: frame, duration: ReactionPanelGrowth.chevronFade)
        }
        let shown = rail.convert(rail.rowViewport, to: card.picker)
        rail.yieldToPanel()
        card.playEntrance(railShown: shown)
        UIView.animate(
            springDuration: ReactionPanelGrowth.response, bounce: 0, initialSpringVelocity: 0, delay: 0,
            options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
            card.frame = final
            card.pickerOffset = .zero
            card.layoutIfNeeded()
        }
        makeRoomForPanel(at: final, animated: true)
        card.animateShadow(from: startShadow, response: ReactionPanelGrowth.response)
        UIView.animate(withDuration: ReactionPanelGrowth.tailFade, delay: 0, options: [.curveEaseOut]) {
            self.rail.alpha = 0
        }
    }

    /// Reduce Motion: the panel fades in where it ends, the rail out.
    private func crossFade(_ card: ReactionPanelCard, to final: CGRect) {
        card.frame = final
        card.pickerOffset = .zero
        card.layoutIfNeeded()
        card.alpha = 0
        UIView.animate(withDuration: ReactionRailUnfurl.fadeDuration, delay: 0, options: [.curveEaseInOut]) {
            card.alpha = 1
            self.rail.alpha = 0
        }
        makeRoomForPanel(at: final, animated: false)
    }

    /// The preview out of the card's way (#3086): on the card's spring, or
    /// at once.
    private func makeRoomForPanel(at final: CGRect, animated: Bool) {
        guard previewContent != nil, let frame = previewFrame(abovePanel: final) else { return }
        guard animated else {
            poseAtRest(frame)
            return
        }
        UIView.animate(
            springDuration: ReactionPanelGrowth.response, bounce: 0, initialSpringVelocity: 0, delay: 0,
            options: [.allowUserInteraction]
        ) {
            self.poseAtRest(frame)
        }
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
            picker.onPullDownAtTop = { [weak self] in self?.dismiss() }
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
        guard isPresented, isExpanded, !isClosing, let card else { return }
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
    }

    #if DEBUG
    /// The panel on show (nil before the first pull). Tests, the demo.
    public var debugPanel: EmotePickerView? { isExpanded ? card?.picker : nil }
    /// The card, in the window's space. Tests.
    public var debugPanelFrame: CGRect? { isExpanded ? card?.frame : nil }
    /// A tap on the panel's tile at `indexPath`, as a finger's. Tests, the demo.
    public func debugPick(at indexPath: IndexPath) {
        guard let picker = debugPanel else { return }
        picker.collectionView(picker.collectionView, didSelectItemAt: indexPath)
    }
    #endif
}
