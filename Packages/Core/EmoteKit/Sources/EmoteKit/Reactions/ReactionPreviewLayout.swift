import CoreGraphics
import Foundation

/// Where the lifted preview and the rail stand (#3086) — the owner's
/// Telegram turned round: « exactement comme telegram sauf que lui le media
/// apparait en dessous et que le media est sur le cote droit, nous il faut
/// qu'il soit centre et que le rail soit dessous ». Pure, so the tests read
/// it without a window.
///
/// ```
///   ┌──────────────────────────────┐
///   │ top safe area + 8 pt         │
///   │     ╭──────────────────╮     │
///   │     │                  │     │ ← the preview: the picture's shape,
///   │     │   the post's     │     │   fitted between the top safe area and
///   │     │   media (a copy) │     │   the rail, centred, the media cards'
///   │     │                  │     │   corner
///   │     ╰──────────────────╯     │
///   │      ○  4 pt                 │ ← the rail's tail, toward the preview
///   │ ╭──●───────────────────────╮ │
///   │ │ ❤️ 😆 🔥 👏 …         (⌃) │ │ ← the rail: the screen's width less
///   │ ╰──────────────────────────╯ │   its 16 pt margins
///   │ bottom safe area + 16 pt     │
///   └──────────────────────────────┘
/// ```
///
/// - **The group is centred**: the preview and the rail under it stand in
///   the middle of the room between the safe areas, so a wide picture sits
///   mid-screen with the rail right under it, and a tall one fills the room.
/// - **The full panel up** (#3078): the preview stays where it rested if it
///   clears the card; else it shrinks, its shape kept, into the room between
///   the top safe area and the card, standing on it — as Telegram moves its
///   message out of the panel's way.
public enum ReactionPreviewLayout {
    /// From the preview's bottom edge to the rail's (its tail's top).
    public static let railGap: CGFloat = 4
    /// From the preview's bottom edge to the full panel's top.
    public static let panelGap: CGFloat = 10
    /// The room's margins: under the top safe area, above the bottom one.
    public static let topMargin: CGFloat = 8
    public static let bottomMargin: CGFloat = 16
    /// The tail's large circle from the preview's leading edge, where
    /// Telegram's stands from its message's.
    public static let tailInset: CGFloat = 24

    /// Where the preview rests (nil with nothing to lift) and the rail's
    /// frame — the tail and the capsule.
    public struct Rest: Equatable, Sendable {
        public let preview: CGRect?
        public let rail: CGRect

        public init(preview: CGRect?, rail: CGRect) {
            self.preview = preview
            self.rail = rail
        }
    }

    /// The room the preview and the rail share: the window between its safe
    /// areas, less the margins.
    public static func room(in bounds: CGRect, safeTop: CGFloat, safeBottom: CGFloat) -> CGRect {
        let top = bounds.minY + safeTop + topMargin
        let bottom = bounds.maxY - safeBottom - bottomMargin
        return CGRect(x: bounds.minX, y: top, width: bounds.width, height: max(0, bottom - top))
    }

    /// The preview of a picture of `picture`'s shape — never past `largest`
    /// when given (a card of text keeps its type's size) — over the rail of
    /// `railSize`, in `bounds`.
    public static func rest(
        picture: CGSize?, largest: CGSize? = nil, railSize: CGSize,
        in bounds: CGRect, safeTop: CGFloat, safeBottom: CGFloat
    ) -> Rest {
        let room = room(in: bounds, safeTop: safeTop, safeBottom: safeBottom)
        let railX = bounds.midX - railSize.width / 2
        let side = ReactionRailLayout.screenMargin
        let box = CGSize(width: bounds.width - 2 * side, height: room.height - railGap - railSize.height)
        guard let picture, let size = fitted(picture, in: box, largest: largest) else {
            let rail = CGRect(
                x: railX, y: room.midY - railSize.height / 2, width: railSize.width, height: railSize.height
            )
            return Rest(preview: nil, rail: rail)
        }
        let group = size.height + railGap + railSize.height
        let top = room.minY + max(0, (room.height - group) / 2)
        let preview = CGRect(x: bounds.midX - size.width / 2, y: top, width: size.width, height: size.height)
        let rail = CGRect(
            x: railX, y: preview.maxY + railGap, width: railSize.width, height: railSize.height
        )
        return Rest(preview: preview, rail: rail)
    }

    /// The preview with the full panel up at `card`: where it rested if it
    /// clears the card, else shrunk — its shape and its centre line kept —
    /// into the room above the card, standing on it.
    public static func abovePanel(
        rest: CGRect, card: CGRect, in bounds: CGRect, safeTop: CGFloat
    ) -> CGRect {
        let limit = card.minY - panelGap
        guard rest.maxY > limit else { return rest }
        let top = bounds.minY + safeTop + topMargin
        let height = max(0, limit - top)
        let scale = rest.height > 0 ? min(1, height / rest.height) : 0
        let size = CGSize(width: rest.width * scale, height: rest.height * scale)
        return CGRect(x: rest.midX - size.width / 2, y: limit - size.height, width: size.width, height: size.height)
    }

    /// The tail's centre along the rail of `rail` (window space) under
    /// `preview`: near the preview's leading edge, as Telegram's stands at
    /// its message's, kept on the capsule's straight edge (`capsuleHeight`'s
    /// half from either end); the rail's middle with no preview.
    public static func tailX(under preview: CGRect?, rail: CGRect, capsuleHeight: CGFloat) -> CGFloat {
        let half = capsuleHeight / 2
        let wanted = preview.map { $0.minX + tailInset - rail.minX } ?? rail.width / 2
        return min(max(wanted, half), max(half, rail.width - half))
    }

    /// `picture`'s shape as large as fits `box` (and `largest`), nil for a
    /// shape or a box with no area.
    static func fitted(_ picture: CGSize, in box: CGSize, largest: CGSize?) -> CGSize? {
        guard picture.width > 0, picture.height > 0, box.width > 0, box.height > 0 else { return nil }
        var scale = min(box.width / picture.width, box.height / picture.height)
        if let largest, largest.width > 0, largest.height > 0 {
            scale = min(scale, largest.width / picture.width, largest.height / picture.height)
        }
        return CGSize(width: picture.width * scale, height: picture.height * scale)
    }
}
