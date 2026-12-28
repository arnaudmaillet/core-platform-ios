import CoreNavigation
import DesignSystem
import UIKit

/// A focused, single-purpose editor for one profile field, pushed from the Edit
/// Profile list (never edited inline there). One `FormField`, focused on
/// arrival, with its limit, its helper and its error.
/// The trailing Save enables only when the value both changed and passes
/// validation; on save it hands the trimmed value back via `Config.onSave` and
/// pops itself.
public final class EditFieldViewController: UIViewController {
    /// Everything that makes one field's editor distinct — so a single screen
    /// serves Name, Username, Bio, Website, etc. without subclassing.
    public struct Config {
        public var title: String
        public var initialValue: String
        public var placeholder: String
        public var multiline: Bool = false
        public var characterLimit: Int?
        public var keyboardType: UIKeyboardType = .default
        public var autocapitalization: UITextAutocapitalizationType = .sentences
        public var autocorrection: UITextAutocorrectionType = .default
        /// A fixed leading glyph shown inside the field, e.g. "@" for username.
        public var prefix: String?
        public var helperText: String?
        /// Returns an error message when the value is invalid, or nil when valid.
        public var validate: ((String) -> String?)?
        /// Receives the trimmed, valid value when the user saves.
        public var onSave: (String) -> Void

        /// The memberwise initializer, spelled out: the profile's editor
        /// builds these from the other target (#2382), and a struct's
        /// implicit one is internal.
        public init(
            title: String, initialValue: String, placeholder: String, multiline: Bool = false,
            characterLimit: Int? = nil, keyboardType: UIKeyboardType = .default,
            autocapitalization: UITextAutocapitalizationType = .sentences,
            autocorrection: UITextAutocorrectionType = .default, prefix: String? = nil,
            helperText: String? = nil, validate: ((String) -> String?)? = nil,
            onSave: @escaping (String) -> Void
        ) {
            self.title = title
            self.initialValue = initialValue
            self.placeholder = placeholder
            self.multiline = multiline
            self.characterLimit = characterLimit
            self.keyboardType = keyboardType
            self.autocapitalization = autocapitalization
            self.autocorrection = autocorrection
            self.prefix = prefix
            self.helperText = helperText
            self.validate = validate
            self.onSave = onSave
        }
    }

    private let config: Config

    /// A paste too long lets in what fits: what goes is in plain sight, unlike
    /// a long text's end.
    private lazy var field = FormField(.init(
        kind: config.multiline ? .lines(minimum: 5) : .line, name: config.title, prefix: config.prefix,
        placeholder: config.placeholder, helper: config.helperText,
        limit: config.characterLimit, longPaste: .letsInWhatFits,
        keyboard: .init(
            type: config.keyboardType, capitals: config.autocapitalization,
            corrects: config.autocorrection != .no, returnKey: .done
        )
    ))

    private lazy var saveButton = UIBarButtonItem(
        title: "Save",
        style: .done,
        target: self,
        action: #selector(saveTapped)
    )

    public init(config: Config) {
        self.config = config
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    public override func viewDidLoad() {
        super.viewDidLoad()
        title = config.title
        view.backgroundColor = Surface.page
        saveButton.identifier = "profile.editField.save"
        navigationItem.rightBarButtonItem = saveButton
        field.text = config.initialValue
        field.onChange = { [weak self] _ in self?.refreshState() }
        field.onReturn = { [weak self] in self?.saveTapped() }
        layout()
        refreshState()
    }

    public override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Focus immediately — the whole point of a dedicated screen is that the
        // keyboard is already up when it lands.
        field.focus()
    }

    private func layout() {
        let page = FormScrollView()
        page.install(on: view)
        field.translatesAutoresizingMaskIntoConstraints = false
        page.addSubview(field)
        let content = page.contentLayoutGuide
        let frame = page.frameLayoutGuide
        NSLayoutConstraint.activate([
            field.topAnchor.constraint(equalTo: content.topAnchor, constant: Spacing.xl),
            field.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -Spacing.lg),
            field.leadingAnchor.constraint(equalTo: frame.leadingAnchor, constant: Spacing.lg),
            field.trailingAnchor.constraint(equalTo: frame.trailingAnchor, constant: -Spacing.lg)
        ])
    }

    // MARK: - State

    private var trimmed: String { field.text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func refreshState() {
        let trimmed = trimmed
        let initialTrimmed = config.initialValue.trimmingCharacters(in: .whitespacesAndNewlines)

        let validationError = config.validate?(trimmed)
        let changed = trimmed != initialTrimmed
        saveButton.isEnabled = changed && validationError == nil && !(trimmed.isEmpty && !allowsEmpty)

        // Nothing is wrong before a change.
        field.error = changed ? validationError : nil
    }

    /// Whether an empty value is a legitimate save (clearing an optional field
    /// like bio/website) vs. one that must stay filled (name/username).
    private var allowsEmpty: Bool { config.validate == nil }

    @objc private func saveTapped() {
        guard saveButton.isEnabled else { return }
        view.endEditing(true)
        config.onSave(trimmed)
        closeScreen()
    }
}

// MARK: - How it is left (#1144)

extension EditFieldViewController: StackScreen {
    public var leaving: ScreenLeaving { .nativeBack }
}
