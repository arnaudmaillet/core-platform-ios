import UIKit

/// The panel's entrance as the card grows (#3078), in Telegram's order
/// (`ReactionPanelGrowth` has the measures):
/// 1. the rail's emotes stay, already drawn: they are the first row;
/// 2. the section title above them fades in as the top edge rises over it;
/// 3. the first row's emote past the rail's window (the chevron's place)
///    pops in;
/// 4. the rows below scale up and fade in, top to bottom;
/// 5. the section bar comes last, its glass materialising as it slides in.
///
/// Core Animation runs it from the moment the card starts to grow; every
/// layer already stands where it ends, held at its start (`fillMode =
/// .backwards`) until its own moment.
extension ReactionPanelCard {
    /// Plays the entrance now; the first row's emotes inside `railShown` —
    /// the rail's row window, in the panel's space — were on show and stay
    /// as they are.
    func playEntrance(railShown: CGRect) {
        let grid = picker.collectionView
        grid.layoutIfNeeded()
        let now = layer.convertTime(CACurrentMediaTime(), from: nil)
        let leads = picker.isLeadingSection(0)
        let firstRowBottom = leads ? (picker.frameOfItem(at: IndexPath(item: 0, section: 0))?.maxY ?? 0) : 0
        var below: [(layer: CALayer, top: CGFloat)] = []
        for indexPath in grid.indexPathsForVisibleItems {
            guard let cell = grid.cellForItem(at: indexPath) else { continue }
            if leads, indexPath.section == 0 {
                let frame = cell.convert(cell.bounds, to: picker)
                guard frame.midX > railShown.maxX else { continue }
                popIn(cell.contentView.layer, at: now + ReactionPanelGrowth.extraEmoteDelay)
            } else {
                below.append((cell.contentView.layer, grid.convert(cell.frame, to: picker).minY))
            }
        }
        let headers = UICollectionView.elementKindSectionHeader
        for indexPath in grid.indexPathsForVisibleSupplementaryElements(ofKind: headers) {
            guard let header = grid.supplementaryView(forElementKind: headers, at: indexPath) else { continue }
            if leads, indexPath.section == 0 {
                header.layer.add(
                    ReactionRailView.appear(
                        at: now + ReactionPanelGrowth.headerDelay, duration: ReactionPanelGrowth.headerFade
                    ),
                    forKey: "grow.appear"
                )
            } else {
                below.append((header.layer, grid.convert(header.frame, to: picker).minY))
            }
        }
        riseRows(below.filter { $0.top >= firstRowBottom - 1 }, from: now)
        materialiseSectionBar()
    }

    /// The rows under the first, by their tops: each scales up from small
    /// and fades in, the next a little later.
    private func riseRows(_ items: [(layer: CALayer, top: CGFloat)], from now: CFTimeInterval) {
        let tops = Array(Set(items.map { $0.top.rounded() })).sorted()
        for item in items {
            let row = (tops.firstIndex(of: item.top.rounded()) ?? 0) + 1
            let begin = now + ReactionPanelGrowth.rowDelay(row)
            item.layer.add(
                ReactionRailView.spring(
                    "transform.scale", from: ReactionPanelGrowth.rowFromScale, to: 1, at: begin,
                    response: ReactionPanelGrowth.rowResponse
                ),
                forKey: "grow.scale"
            )
            item.layer.add(
                ReactionRailView.appear(at: begin, duration: ReactionPanelGrowth.rowFade), forKey: "grow.appear"
            )
        }
    }

    /// An emote of the first row the rail had no slot for: it pops in at
    /// the chevron's place, as a rail's emote does.
    private func popIn(_ layer: CALayer, at begin: CFTimeInterval) {
        layer.add(
            ReactionRailView.spring(
                "transform.scale", from: ReactionRailUnfurl.popFromScale, to: 1, at: begin,
                response: ReactionRailUnfurl.popResponse, bounce: ReactionRailUnfurl.popBounce
            ),
            forKey: "grow.pop"
        )
        layer.add(ReactionRailView.appear(at: begin), forKey: "grow.appear")
    }

    /// The section bar, last: its glass materialises (the system's own
    /// appearance for an effect set in an animation) as it slides up.
    ///
    /// ⚠️ NOT AN OPACITY ANIMATION ON THE GLASS: a visual effect view under
    /// a fading alpha renders wrong; setting its effect is the glass's way in.
    private func materialiseSectionBar() {
        let glass = picker.sectionBarGlass
        let effect = glass.effect
        glass.effect = nil
        glass.contentView.alpha = 0
        glass.transform = CGAffineTransform(translationX: 0, y: ReactionPanelGrowth.barSlide)
        UIView.animate(
            withDuration: ReactionPanelGrowth.barFade, delay: ReactionPanelGrowth.barDelay,
            options: [.curveEaseOut, .allowUserInteraction]
        ) {
            glass.effect = effect ?? Self.sectionBarEffect()
            glass.contentView.alpha = 1
            glass.transform = .identity
        }
    }

    /// The panel's own bar glass (`EmotePickerView.didMoveToWindow`).
    static func sectionBarEffect() -> UIVisualEffect {
        let effect = UIGlassEffect(style: .regular)
        effect.isInteractive = true
        return effect
    }
}
