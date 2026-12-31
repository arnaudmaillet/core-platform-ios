import DesignSystem
import UIKit

/// A screen that started a call and shows it is out: the control that
/// started it in its held load (#2020; a spinner, #827), the inputs locked,
/// until the call ends.
@MainActor
protocol WorkingIndicating: AnyObject {
    func setWorking(_ working: Bool)
    /// The call answered: the load ends, and `completion` runs once the
    /// answer may show — at once, or at the end of a drawn load's minimum
    /// (#2270).
    func endWorking(completion: @escaping @MainActor () -> Void)
}

extension WorkingIndicating {
    /// `endWorking(completion:)`, awaited: the caller's next step — the next
    /// screen, an error — never shows before the load has ended (#2270).
    func endWorking() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            endWorking { continuation.resume() }
        }
    }
}

/// The shape every sign-up step shares (guest mode B4): the flow's hero
/// header, the step's own rows, and one full-width primary button — on the
/// bottom-anchored table the credential screens use, so a step sits above
/// the keyboard like the rest of the flow.
class SignUpStepViewController: AuthStepTableViewController {
    private let emoji: String
    private let heading: String
    private let subtitle: String
    /// The step's rows, in one card. Set by the subclass in `viewDidLoad`
    /// before `super`'s table loads.
    var rows: [UITableViewCell] = []
    /// Rows under the button (a link, a note).
    var trailingRows: [UITableViewCell] = []
    var onTrailingRowSelected: ((Int) -> Void)?

    /// The app's button at its form size (#2020): its press, its haptic,
    /// its gating while the input is incomplete, its held load while a call
    /// runs.
    lazy var primaryButton: AppButton = {
        let button = AppButton(aspect: .pill(.prominent), size: .form, content: .title(""))
        button.addAction(UIAction { [weak self] _ in self?.primaryTapped() }, for: .primaryActionTriggered)
        // × and the back grey only once the load shows (#2270).
        button.onLoadShownChange = { [weak self] shown in
            (self?.navigationController as? ContentFittingNavigationController)?.setFormGreyed(shown)
        }
        return button
    }()

    private lazy var buttonCell: UITableViewCell = AuthButtonCell(hosting: primaryButton)

    init(emoji: String, title: String, subtitle: String, buttonTitle: String) {
        self.emoji = emoji
        self.heading = title
        self.subtitle = subtitle
        super.init(style: .insetGrouped)
        primaryButton.setContent(.title(buttonTitle), animated: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The step's action. Subclasses override.
    func primaryTapped() {}

    /// The button's held load (#2020), back disabled, inputs locked — while a
    /// call runs: sending a code, verifying it, creating the account. The
    /// load ignores re-taps and keeps its ground (not greyed as disabled).
    /// The form's × and back are DISABLED, not hidden (#2022): the bar keeps
    /// its shape (`ContentFittingNavigationController.setFormWorking`) —
    /// locked at once, greyed only once the load shows (#2270).
    func setWorking(_ working: Bool) {
        guard !working else {
            primaryButton.setPhase(.loading, animated: true)
            primaryButton.isEnabled = true
            (navigationController as? ContentFittingNavigationController)?.setFormWorking(true)
            view.isUserInteractionEnabled = false
            Haptics.prepare(.error)
            view.endEditing(true)
            return
        }
        endWorking {}
    }

    /// The load ends — after its minimum when drawn — and the step opens
    /// again with it, then `completion` (#2270).
    ///
    /// ⚠️ FINAL: overridable, its vtable entry was mangled with a `@Sendable`
    /// closure its definition lacks, and the test bundle failed to link.
    final func endWorking(completion: @escaping @MainActor () -> Void) {
        primaryButton.setPhase(.content, animated: true) { [weak self] in
            if let self {
                primaryButton.isEnabled = canContinue
                (navigationController as? ContentFittingNavigationController)?.setFormWorking(false)
                view.isUserInteractionEnabled = true
            }
            completion()
        }
    }

    /// A spinner on the trailing row at `index` — a link that started a call
    /// ("Resend Code") — and the row deaf to taps until the call ends (#827).
    ///
    /// ⚠️ AN ACCESSORY, NOT THE ROW'S TEXT. A row may rewrite its own content
    /// while the call runs (the resend countdown does, every second), and a
    /// spinner kept in that configuration would be wiped by the next tick.
    func setTrailingRowWorking(_ working: Bool, at index: Int) {
        guard trailingRows.indices.contains(index) else { return }
        let row = trailingRows[index]
        if working {
            let spinner = AppLoaderView(size: .medium)
            spinner.startAnimating()
            row.accessoryView = spinner
        } else {
            row.accessoryView = nil
        }
        row.isUserInteractionEnabled = !working
    }

    /// Whether the step's input is complete. Subclasses override.
    var canContinue: Bool { true }

    func refreshButton() {
        primaryButton.isEnabled = canContinue
    }

    /// The code the step asks for, when it asks for one.
    var codeField: FormField? { nil }

    /// A wrong code is said under its field (#3185), where the next one is
    /// typed; everything else in an alert.
    func present(error: Error) {
        Haptics.play(.error)
        let message = (error as? AuthError).map(AuthMessages.message(for:)) ?? "Something went wrong. Try again."
        if let codeField, let error = error as? AuthError, error.isWrongCode {
            codeField.error = message
            return
        }
        let alert = UIAlertController(title: "Couldn\u{2019}t Continue", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        refreshButton()
    }

    // MARK: - Table

    private enum Section: Int, CaseIterable { case rows, button, trailing }

    override func numberOfSections(in tableView: UITableView) -> Int { Section.allCases.count }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch Section(rawValue: section)! {
        case .rows: rows.count
        case .button: 1
        case .trailing: trailingRows.count
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch Section(rawValue: indexPath.section)! {
        case .rows: rows[indexPath.row]
        case .button: buttonCell
        case .trailing: trailingRows[indexPath.row]
        }
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard Section(rawValue: indexPath.section) == .trailing else { return }
        onTrailingRowSelected?(indexPath.row)
    }

    override func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        guard Section(rawValue: section) == .rows else { return nil }
        return makeHeroHeader(emoji: emoji, title: heading, subtitle: subtitle)
    }

    override func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        switch Section(rawValue: section)! {
        case .rows: UITableView.automaticDimension
        case .button: Spacing.lg - Self.collapsedFooterHeight
        case .trailing: trailingRows.isEmpty ? Self.collapsedFooterHeight : Spacing.md - Self.collapsedFooterHeight
        }
    }
}

extension SignUpStepViewController: WorkingIndicating {}
