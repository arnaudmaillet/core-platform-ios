import UIKit

/// A tile of the panel's first section (#3078): the post's reaction with its
/// count, drawn by the rail's own slot (`ReactionRailSlot`) in the rail's own
/// square, so the rail's emotes become the panel's first row without a
/// pixel moving. The cell takes the touch (the slot is inert inside it), as
/// every tile of the panel does.
@MainActor
final class ReactionPanelCell: UICollectionViewCell {
    static let reuseID = "ReactionPanelCell"
    let slot = ReactionRailSlot()
    private var rail: ReactionRailLayout?
    /// VoiceOver's actions besides the tap (#3216).
    var repeatActions: (() -> [UIAccessibilityCustomAction])?

    override var accessibilityCustomActions: [UIAccessibilityCustomAction]? {
        get { repeatActions?() }
        set { _ = newValue }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundConfiguration = .clear()
        slot.isUserInteractionEnabled = false
        slot.isAccessibilityElement = false
        contentView.addSubview(slot)
        isAccessibilityElement = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Shows `item` laid out as a slot of `rail`: its emote on the rail's
    /// line, its count under it.
    func configure(_ item: ReactionRailItem, rail: ReactionRailLayout, engine: EmoteEngine, font: UIFont) {
        slot.countLabel.font = font
        // Afresh each time: a cell scrolled off gave its art back.
        slot.tile.configure(item.emote, engine: engine, prefersAnimation: true)
        slot.apply(item)
        self.rail = rail
        placeSlot()
        accessibilityLabel = slot.accessibilityLabel
        accessibilityValue = slot.accessibilityValue
        accessibilityTraits = slot.accessibilityTraits
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        placeSlot()
    }

    /// The slot over the cell, its emote and count where the rail's slot
    /// draws them.
    private func placeSlot() {
        guard let rail else { return }
        slot.frame = contentView.bounds
        slot.place(rail, slot: 0, dx: rail.pitch / 2 - rail.slotCentreX(0))
    }

    /// The tap's reaction: one more on the count, the reacted tint.
    func apply(_ item: ReactionRailItem, animated: Bool) {
        slot.apply(item, animated: animated)
        accessibilityValue = slot.accessibilityValue
        accessibilityTraits = slot.accessibilityTraits
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        slot.tile.clear()
    }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            UIView.animate(withDuration: 0.12, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.slot.tile.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.85, y: 0.85) : .identity
            }
        }
    }
}
