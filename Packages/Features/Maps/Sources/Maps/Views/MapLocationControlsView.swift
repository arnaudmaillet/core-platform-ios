import DesignSystem
import UIKit

/// The "See posts around you" card, on a row above the people's (guest mode
/// §3.1), while nothing at all is open on the map (a member without location,
/// decision 9). It says what allowing location does, or, once denied, where to
/// turn it back on. The location arrow that shared the row is in the top bar
/// (`MapLocateBarItem`, #3162).
///
/// The row passes every touch outside the card through to the map.
final class MapLocationControlsView: UIView {
    enum Face: Equatable {
        /// Nothing shown: the row takes no room.
        case none
        case card(LocationPermission)
    }

    /// The card was tapped, with the permission it showed.
    var onTap: ((LocationPermission) -> Void)?

    private(set) var face: Face = .none
    private let card = UIButton(configuration: .glass())

    override init(frame: CGRect) {
        super.init(frame: frame)
        card.configuration?.cornerStyle = .large
        card.configuration?.imagePadding = Spacing.md
        card.configuration?.titleAlignment = .leading
        card.configuration?.contentInsets = NSDirectionalEdgeInsets(
            top: Spacing.md, leading: Spacing.lg, bottom: Spacing.md, trailing: Spacing.lg
        )
        card.contentHorizontalAlignment = .leading
        card.accessibilityIdentifier = "map.location-card"
        card.addAction(UIAction { [weak self] _ in self?.tapped() }, for: .primaryActionTriggered)

        PressFeedback.attach(to: card, sound: nil)
        card.translatesAutoresizingMaskIntoConstraints = false
        addSubview(card)
        let margin = Spacing.lg
        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: topAnchor),
            card.leadingAnchor.constraint(equalTo: leadingAnchor, constant: margin),
            card.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -margin),
            card.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        apply(.none)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func apply(_ face: Face) {
        self.face = face
        if case .card(let permission) = face {
            var title = AttributedString("See posts around you")
            title.font = .appFont(forTextStyle: .headline)
            card.configuration?.attributedTitle = title
            card.configuration?.subtitle = permission == .denied
                ? "Location is off. Turn it on in Settings to open the country you're in."
                : "Allow location to open the country you're in."
            card.configuration?.image = (permission == .denied ? AppSymbol.locationSlash : .location).image(
                role: .mark, UIImage.SymbolConfiguration(pointSize: 20, weight: .semibold)
            )
            card.accessibilityHint = permission == .denied ? "Opens Settings" : nil
        }
        isHidden = face == .none
    }

    private func tapped() {
        if case .card(let permission) = face { onTap?(permission) }
    }

    /// The card shown, in `view`'s points (#2921: the map's faces keep clear
    /// of it). Nil: none.
    func shownControlFrame(in view: UIView) -> CGRect? {
        guard !isHidden, alpha > 0.01, window != nil else { return nil }
        return card.convert(card.bounds, to: view)
    }

    /// Only the card takes touches; the rest of the row is the map's.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let hit = super.hitTest(point, with: event), hit.isDescendant(of: card) else { return nil }
        return hit
    }
}
