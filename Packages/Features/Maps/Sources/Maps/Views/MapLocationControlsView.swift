import DesignSystem
import UIKit

/// The map's way to the device's country (guest mode §3.1), on a row above
/// the filter bars:
///
/// - the **card** — "See posts around you" — while nothing at all is open on
///   the map (a guest without location, decision 9). It says what allowing
///   location does, or, once denied, where to turn it back on;
/// - otherwise the **locate button** at the trailing edge — the same question
///   in a glyph, and, once allowed, the way back to the country the device is
///   in.
///
/// Either one is how location is ever asked for: in context, never at launch.
/// The row passes every touch outside its controls through to the map.
final class MapLocationControlsView: UIView {
    enum Face: Equatable {
        /// Nothing shown (no locator).
        case none
        case card(LocationPermission)
        case button(LocationPermission)
    }

    /// The card or the button was tapped, with the permission it showed.
    var onTap: ((LocationPermission) -> Void)?

    private(set) var face: Face = .none
    private let card = UIButton(configuration: .glass())
    private let locateButton = UIButton(configuration: .glass())
    /// The button's row, so the button keeps its size at the trailing end.
    private let buttonRow = UIView()

    static let buttonSize: CGFloat = 44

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

        locateButton.configuration?.cornerStyle = .capsule
        locateButton.accessibilityIdentifier = "map.locate"
        locateButton.addAction(UIAction { [weak self] _ in self?.tapped() }, for: .primaryActionTriggered)

        for control in [card, locateButton] {
            PressFeedback.attach(to: control, sound: nil)
        }
        // A stack, so the hidden face takes no room: the card spans the row,
        // the button stands at its trailing end in a row of its own.
        locateButton.translatesAutoresizingMaskIntoConstraints = false
        buttonRow.addSubview(locateButton)
        let stack = UIStackView(arrangedSubviews: [card, buttonRow])
        stack.axis = .vertical
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        let margin = Spacing.lg
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: margin),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -margin),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),

            locateButton.topAnchor.constraint(equalTo: buttonRow.topAnchor),
            locateButton.trailingAnchor.constraint(equalTo: buttonRow.trailingAnchor),
            locateButton.bottomAnchor.constraint(equalTo: buttonRow.bottomAnchor),
            locateButton.widthAnchor.constraint(equalToConstant: Self.buttonSize),
            locateButton.heightAnchor.constraint(equalToConstant: Self.buttonSize),
        ])
        apply(.none)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func apply(_ face: Face) {
        self.face = face
        switch face {
        case .none:
            card.isHidden = true
            buttonRow.isHidden = true
            card.isEnabled = false
            locateButton.isEnabled = false
        case .card(let permission):
            card.isHidden = false
            buttonRow.isHidden = true
            card.isEnabled = true
            locateButton.isEnabled = false
            var title = AttributedString("See posts around you")
            title.font = .appFont(forTextStyle: .headline)
            card.configuration?.attributedTitle = title
            card.configuration?.subtitle = permission == .denied
                ? "Location is off. Turn it on in Settings to open the country you're in."
                : "Allow location to open the country you're in."
            card.configuration?.image = UIImage.symbol(named: permission == .denied ? "location.slash" : "location.fill", configuration: UIImage.SymbolConfiguration(pointSize: 20, weight: .semibold))
            card.accessibilityHint = permission == .denied ? "Opens Settings" : nil
        case .button(let permission):
            card.isHidden = true
            buttonRow.isHidden = false
            card.isEnabled = false
            locateButton.isEnabled = true
            glyph = UIImage.symbol(named: permission == .allowed ? "location.fill" : "location", configuration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold))
            locateButton.configuration?.image = isShowingLocating ? nil : glyph
            locateButton.accessibilityLabel = permission == .allowed
                ? "Go to the country you're in" : "Use your location"
            locateButton.accessibilityHint = permission == .denied ? "Opens Settings" : nil
        }
        isHidden = face == .none
    }

    // MARK: - Locating (#1775)

    /// The button's glyph, held while the loader takes its place.
    private var glyph: UIImage?
    private var isShowingLocating = false
    private lazy var locatingLoader: AppLoaderView = {
        let loader = AppLoaderView(size: .medium)
        loader.translatesAutoresizingMaskIntoConstraints = false
        loader.isAccessibilityElement = false
        locateButton.addSubview(loader)
        NSLayoutConstraint.activate([
            loader.centerXAnchor.constraint(equalTo: locateButton.centerXAnchor),
            loader.centerYAnchor.constraint(equalTo: locateButton.centerYAnchor),
        ])
        return loader
    }()
    /// The wait's clock: the loader's grace and the give-up both read it, so
    /// a test steps them. Set before the first wait.
    var clock: LoadingClock = .system
    private lazy var locatingGate = LoaderGate(clock: clock) { [weak self] showing in self?.showLocating(showing) }
    /// Bumped by every wait, so an old wait's give-up cannot end a newer one.
    private var waitGeneration = 0

    /// Waiting for the device's first fix after a tap (#1775): past the
    /// loader's grace, the kit's loader in the glyph's place. Past
    /// `LoadingTiming.takingLonger` the wait ends and `onGiveUp` says so.
    func setLocating(_ locating: Bool, onGiveUp: (@MainActor () -> Void)? = nil) {
        waitGeneration += 1
        guard locating else { return locatingGate.end() }
        locatingGate.begin()
        let generation = waitGeneration
        clock.after(LoadingTiming.takingLonger) { [weak self] in
            guard let self, waitGeneration == generation, isLocating else { return }
            locatingGate.end()
            onGiveUp?()
        }
    }

    var isLocating: Bool { locatingGate.isArmed || locatingGate.isShowing }

    private func showLocating(_ showing: Bool) {
        isShowingLocating = showing
        locateButton.configuration?.image = showing ? nil : glyph
        showing ? locatingLoader.startAnimating() : locatingLoader.stopAnimating()
        locateButton.accessibilityValue = showing ? "Finding where you are" : nil
    }

    #if DEBUG
    /// Internal for tests: runs the loader's grace out.
    func debugElapseLocatingGrace() { locatingGate.debugElapseGrace() }
    /// Internal for tests: whether the loader stands in the glyph's place.
    var debugShowsLocating: Bool { isShowingLocating }
    #endif

    private func tapped() {
        switch face {
        case .none: break
        case .card(let permission), .button(let permission): onTap?(permission)
        }
    }

    /// The control shown — the card or the button — in `view`'s points
    /// (#2921: the MVP's faces keep clear of it). Nil: none.
    func shownControlFrame(in view: UIView) -> CGRect? {
        guard !isHidden, alpha > 0.01, window != nil else { return nil }
        let control: UIView = buttonRow.isHidden ? card : locateButton
        guard !control.isHidden, !(control.superview?.isHidden ?? false) else { return nil }
        return control.convert(control.bounds, to: view)
    }

    /// Only the controls take touches; the rest of the row — the stack and
    /// the button's row included — is the map's.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let hit = super.hitTest(point, with: event),
              hit.isDescendant(of: card) || hit.isDescendant(of: locateButton) else { return nil }
        return hit
    }
}

