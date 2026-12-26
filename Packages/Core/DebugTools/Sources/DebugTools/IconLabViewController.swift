#if DEBUG
import DesignSystem
import UIKit

/// The Icon lab (#2877): every custom glyph (`AppSymbol.allCases`) in the
/// contexts the app draws it in, for the owner's eye on a device. Opened from
/// the debug dashboard's Labs.
///
/// - **The list**: each glyph by name, at 12, 17 and 34 pt, then in a button
///   with a title the way the profile draws its website (#2876: a footnote
///   glyph beside a semibold subheadline title, no insets).
/// - **Tap a row** and the selected glyph goes into the real chrome: both
///   navigation bar items, the tab bar below (its fill when the tab is
///   selected, by `SymbolRole`), a toast, and the bar's menu, which lists
///   every glyph as menu rows.
///
/// The tests that hold every glyph to the same contexts are DesignSystem's
/// `SymbolMarginTests`, `SymbolSourceTests` and `SymbolContainerTests`.
public final class IconLabViewController: UIViewController {
    private let scroll = UIScrollView()
    private let column = UIStackView()
    private let tabBar = UITabBar()
    private var selected: AppSymbol = .link

    public init() {
        super.init(nibName: nil, bundle: nil)
        title = "Icon lab"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override public func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Surface.page
        scroll.alwaysBounceVertical = true
        column.axis = .vertical
        column.spacing = Spacing.md
        column.alignment = .fill
        for piece in [scroll, column, tabBar] as [UIView] { piece.translatesAutoresizingMaskIntoConstraints = false }
        view.addSubview(scroll)
        scroll.addSubview(column)
        view.addSubview(tabBar)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: tabBar.topAnchor),
            column.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: Spacing.md),
            column.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -Spacing.xl),
            column.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor, constant: Spacing.lg),
            column.trailingAnchor.constraint(equalTo: scroll.frameLayoutGuide.trailingAnchor, constant: -Spacing.lg),
            tabBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tabBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tabBar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
        ])
        let hint = UILabel()
        hint.text = "Tap a glyph: it goes into both bar items, the tab bar, a toast, and the menu (every glyph as menu rows)."
        hint.font = .appFont(forTextStyle: .footnote)
        hint.textColor = .secondaryLabel
        hint.numberOfLines = 0
        hint.adjustsFontForContentSizeCategory = true
        column.addArrangedSubview(hint)
        for symbol in AppSymbol.allCases { column.addArrangedSubview(row(for: symbol)) }
        show(selected, toast: false)
    }

    // MARK: - The list

    private static let sizes: [CGFloat] = [12, 17, 34]

    private func row(for symbol: AppSymbol) -> UIView {
        let name = UILabel()
        name.text = symbol.rawValue
        name.font = .appMonospacedDigitFont(forTextStyle: .caption1)
        name.textColor = .secondaryLabel
        let glyphs = UIStackView(arrangedSubviews: Self.sizes.map { size in
            let image = UIImageView(image: symbol.image(AppSymbol.fixed(size)))
            image.tintColor = .label
            image.contentMode = .center
            return image
        })
        glyphs.axis = .horizontal
        glyphs.spacing = Spacing.md
        glyphs.alignment = .lastBaseline
        let titled = Self.titledButton(symbol)
        titled.addAction(UIAction { [weak self] _ in self?.show(symbol, toast: true) }, for: .primaryActionTriggered)
        let line = UIStackView(arrangedSubviews: [glyphs, UIView(), titled])
        line.axis = .horizontal
        line.alignment = .center
        line.spacing = Spacing.md
        let stack = UIStackView(arrangedSubviews: [name, line])
        stack.axis = .vertical
        stack.spacing = Spacing.xs
        stack.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(rowTapped(_:))))
        stack.accessibilityIdentifier = symbol.rawValue
        return stack
    }

    /// The glyph beside a title as the profile's website draws it (#2876).
    static func titledButton(_ symbol: AppSymbol) -> UIButton {
        var configuration = UIButton.Configuration.inlineLink(symbol: symbol.rawValue, ink: .label)
        configuration.title = symbol.accessibilityLabel
        return UIButton(configuration: configuration)
    }

    @objc private func rowTapped(_ recognizer: UITapGestureRecognizer) {
        guard let name = recognizer.view?.accessibilityIdentifier, let symbol = AppSymbol(rawValue: name) else { return }
        show(symbol, toast: true)
    }

    // MARK: - The chrome

    private func show(_ symbol: AppSymbol, toast: Bool) {
        selected = symbol
        let close = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in
            self?.closePresentation()
        })
        navigationItem.leftBarButtonItems = [close, UIBarButtonItem(image: BarItems.glyph(symbol.image()), style: .plain, target: nil, action: nil)]
        let menu = UIMenu(children: AppSymbol.allCases.map { glyph in
            UIAction(title: glyph.rawValue, image: glyph.image(), state: glyph == symbol ? .on : .off) { [weak self] _ in
                self?.show(glyph, toast: true)
            }
        })
        navigationItem.rightBarButtonItems = [
            UIBarButtonItem(title: "Menu", image: nil, primaryAction: nil, menu: menu),
            UIBarButtonItem(image: BarItems.glyph(symbol.image()), style: .plain, target: nil, action: nil),
        ]
        let items = (0..<4).map { index in
            UITabBarItem(
                title: index == 0 ? symbol.accessibilityLabel : nil,
                image: symbol.image(role: .control, isOn: false),
                selectedImage: symbol.image(role: .control, isOn: true)
            )
        }
        tabBar.setItems(items, animated: false)
        tabBar.selectedItem = items.first
        if toast { Feedback.success(symbol.rawValue, symbol: symbol.rawValue, from: self) }
    }
}
#endif
