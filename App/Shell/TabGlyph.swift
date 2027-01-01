import DesignSystem
import UIKit

extension TabGlyph {
    /// The image the tab wears. With nothing to count, a template the bar inks
    /// as it inks every tab; with a count, the glyph in the label's ink and the
    /// count cut into it in the accent (`TabCountBadge`, #3258).
    ///
    /// ⚠️ THE COUNTED ONE IS BAKED, for `traits` — the window's, the app's own
    /// appearance included (#1501) — as the top bar's bell is
    /// (`NotificationsBell.image`): the bar inks a template in one colour.
    ///
    /// ⚠️ ONE BOX FOR EVERY STATE (the owner, 2026-10-15): the plain glyph is
    /// drawn into its badge variant's box, and the count's room is kept out of
    /// what the bar lays out, so the glyph never moves nor shrinks.
    ///
    /// ⚠️ NOT the badge symbol with its badge clear: its glyph is NOTCHED
    /// around the badge, and the paper plane showed its tip cut off with no
    /// badge in sight (the owner, on a device).
    ///
    /// Drawn once per face (#2116): the bar asks again on every move between
    /// Shots' dark bar and the app's own, and redrawing identical images sat in
    /// that tab switch's turn. Of the counted ones, the last count's alone are
    /// kept.
    @MainActor
    func image(selected: Bool, count: Int = 0, traits: UITraitCollection = .current) -> UIImage? {
        let text = count > 0 ? BadgeCount.text(for: count) : nil
        let key = FaceKey(
            glyph: self, selected: selected, count: text,
            style: text == nil ? 0 : traits.userInterfaceStyle.rawValue,
            contrast: text == nil ? 0 : traits.accessibilityContrast.rawValue,
            scale: traits.displayScale
        )
        if let drawn = Self.faces[key] { return drawn }
        guard let plain = plainFace(selected: selected) else { return nil }
        let drawn = TabCountBadge.face(plain, count: count, traits: traits)
        if let text { Self.faces = Self.faces.filter { $0.key.count == nil || $0.key.count == text } }
        Self.faces[key] = drawn
        return drawn
    }

    private struct FaceKey: Hashable {
        let glyph: TabGlyph
        let selected: Bool
        let count: String?
        let style: Int
        let contrast: Int
        let scale: CGFloat
    }

    @MainActor private static var faces: [FaceKey: UIImage] = [:]

    @MainActor
    private func plainFace(selected: Bool) -> UIImage? {
        let config = TabGlyph.symbolConfiguration
        guard let box = symbol(selected: selected, badged: true).image(config),
              let glyph = symbol(selected: selected, badged: false).image(config) else { return nil }
        return Self.template(glyph, inBoxOf: box)
    }

    /// `glyph` drawn into `box`'s size, its leading edge and baseline on the
    /// box's — the bottom-left corner — as a template.
    @MainActor
    static func template(_ glyph: UIImage, inBoxOf box: UIImage) -> UIImage {
        TabFaces.template(glyph, inBox: box.size, baseline: box.baselineOffsetFromBottom ?? 0)
    }
}

/// A tab coordinator whose bar item wears a `TabGlyph`.
@MainActor
protocol GlyphTab: AnyObject {
    var tab: UITab { get }
    var glyph: TabGlyph { get }
    /// How many things wait in the tab: the count cut into its glyph.
    var unreadCount: Int { get }
    /// Called when `unreadCount` changes, for the shell to repaint.
    var onUnreadChange: (() -> Void)? { get set }
}

extension HomeTabCoordinator: GlyphTab {
    var glyph: TabGlyph { .home }
    /// Home counts nothing.
    var unreadCount: Int { 0 }
    var onUnreadChange: (() -> Void)? {
        get { nil }
        set {}
    }
}
