import DesignSystem
import UIKit

/// Home, Messages and a guest's Settings play their own animation when they
/// are tapped (#3179), or when a swipe between the tabs is let go on them: the
/// selected face changes at once, as the bar's own, then that face moves.
/// Never a passage from outline to fill, and never on a selection the app
/// made itself: `shouldSelectTab` is only asked for a touch, and `onTabSwiped`
/// only told by a finger.
extension MainTabCoordinator {
    func makeTabIcons() -> [TabGlyph: AnimatedTabIcon] {
        var icons: [TabGlyph: AnimatedTabIcon] = [:]
        for case let (_, tab as any GlyphTab) in orderedTabs {
            icons[tab.glyph] = AnimatedTabIcon(tab.glyph, draw: { [weak self, weak tab] in
                guard let self, let tab, let face = movingFace(of: tab) else { return }
                tab.tab.setSelectedFace(face)
            }, rest: { [weak self] in
                self?.refreshTabGlyphs()
            })
        }
        return icons
    }

    func playTabIcon(of tab: UITab) {
        for case let (_, glyphTab as any GlyphTab) in orderedTabs {
            if glyphTab.tab === tab { tabIcons[glyphTab.glyph]?.tapped() } else { tabIcons[glyphTab.glyph]?.stop() }
        }
        profileTab?.playGuestSettings(isSelected: tab === profileTab?.tab)
    }

    /// The selected face as it moves, nil at rest.
    func movingFace(of tab: any GlyphTab) -> UIImage? {
        guard let icon = tabIcons[tab.glyph], icon.isMoving,
              let box = tab.glyph.symbol(selected: true, badged: true).image(TabGlyph.symbolConfiguration),
              let face = icon.face(inBox: box, traits: barTraits) else { return nil }
        return TabCountBadge.face(face, count: tab.unreadCount, traits: barTraits)
    }
}
