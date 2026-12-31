import DesignSystem
import UIKit

// The steps of signing up or in with a code (guest mode B4, #449). Each is a
// screen of the flow's navigation stack; `LoginFlowCoordinator` decides what
// follows what and makes the calls.

// MARK: - Email

/// "Continue with email": the address a code goes to. No password — the code
/// proves the address, for an account that exists and one that doesn't yet.
final class EmailEntryViewController: SignUpStepViewController {
    var onContinue: ((String) -> Void)?
    private let field = FormField(.init(
        name: "Email", placeholder: "Email",
        keyboard: .init(
            type: .emailAddress, content: .emailAddress, capitals: .none, corrects: false, returnKey: .go
        ),
        ground: .row
    ))

    init() {
        super.init(
            emoji: "\u{2709}\u{FE0F}", title: "Your Email",
            subtitle: "We\u{2019}ll send you a code to sign in or create your account.",
            buttonTitle: "Send Code"
        )
    }

    override func viewDidLoad() {
        field.inputIdentifier = "signup.email"
        field.onChange = { [weak self] _ in self?.refreshButton() }
        field.onReturn = { [weak self] in self?.primaryTapped() }
        rows = [FormFieldCell(field)]
        super.viewDidLoad()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        focusAlongTransition(field)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        field.focus()
    }

    private var address: String? {
        let raw = field.text.trimmingCharacters(in: .whitespaces)
        // An address, not a bare username: the code goes to a mailbox.
        guard raw.contains("@"), let normalized = EmailAddress.normalize(raw) else { return nil }
        return normalized
    }

    override var canContinue: Bool { address != nil }

    override func primaryTapped() {
        guard let address else { return }
        onContinue?(address)
    }
}

// MARK: - Code

/// The six digits sent by email or SMS. Submits on the sixth digit; a new
/// code can be asked for once the server's resend delay has passed.
final class VerificationCodeViewController: SignUpStepViewController {
    var onSubmit: ((String) -> Void)?
    var onResend: (() -> Void)?
    private static let length = 6
    private let field = FormField(.init(
        kind: .code(.digits(length)), name: "Code", placeholder: "6-digit code", ground: .row
    ))
    private lazy var resendCell = makeLinkCell(title: "Resend Code")
    /// When a new code may be asked for. Readable inside the module so a test
    /// can check that a step coming back keeps its deadline (#784).
    private(set) var resendAvailableAt = Date()
    /// Readable inside the module so a test can watch the countdown end with
    /// its screen (#784); only this screen starts or stops it.
    private(set) var resendTimer: Timer?

    init(destination: String, resendAfter: TimeInterval) {
        super.init(
            emoji: "\u{1F511}", title: "Enter the Code",
            subtitle: "Sent to \(destination).", buttonTitle: "Continue"
        )
        resendAvailableAt = Date().addingTimeInterval(resendAfter)
    }

    override func viewDidLoad() {
        field.inputIdentifier = "signup.code"
        field.onChange = { [weak self] _ in self?.codeChanged() }
        rows = [FormFieldCell(field)]
        trailingRows = [resendCell]
        onTrailingRowSelected = { [weak self] _ in self?.resendTapped() }
        super.viewDidLoad()
        startResendCountdown()
    }

    /// Back on screen, a later step popped: the countdown picks up from the
    /// time still left, which the stop below never touched.
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        focusAlongTransition(field)
        guard resendTimer?.isValid != true else { return }
        if resendAvailableAt > Date() {
            startResendCountdown()
        } else {
            updateResendRow()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        field.focus()
    }

    /// ⚠️ THE COUNTDOWN STOPS WHEN THE STEP LEAVES THE SCREEN (#784), popped
    /// or covered by the next step. The release check in the timer only
    /// catches a step that is freed; a step kept on the stack under the next
    /// one ticked away unseen.
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        resendTimer?.invalidate()
        resendTimer = nil
    }

    override var canContinue: Bool { field.text.count == Self.length }

    private func codeChanged() {
        refreshButton()
        if canContinue { primaryTapped() }
    }

    override func primaryTapped() {
        guard canContinue else { return }
        onSubmit?(field.text)
    }

    /// After a refusal: the field clears and takes the next attempt.
    func clearCode() {
        field.text = ""
        refreshButton()
        field.focus()
    }

    override var codeField: FormField? { field }

    /// A new code is on its way: the countdown starts over.
    func codeResent(resendAfter: TimeInterval) {
        resendAvailableAt = Date().addingTimeInterval(resendAfter)
        startResendCountdown()
    }

    private func resendTapped() {
        guard Date() >= resendAvailableAt else { return }
        onResend?()
    }

    private func startResendCountdown() {
        resendTimer?.invalidate()
        updateResendRow()
        // ⚠️ THE TIMER ENDS WITH ITS SCREEN (#784): its only `invalidate()` was
        // in `updateResendRow`, which never runs once the screen is gone, so
        // backing out mid-countdown left a 1 Hz timer for the session.
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] timer in
            guard self != nil else { return timer.invalidate() }
            MainActor.assumeIsolated { self?.updateResendRow() }
        }
        RunLoop.main.add(timer, forMode: .common)
        resendTimer = timer
    }

    private func updateResendRow() {
        let remaining = Int(ceil(resendAvailableAt.timeIntervalSinceNow))
        var content = resendCell.contentConfiguration as? UIListContentConfiguration
        if remaining > 0 {
            content?.text = "Resend Code in \(remaining)s"
            content?.textProperties.color = .secondaryLabel
        } else {
            content?.text = "Resend Code"
            content?.textProperties.color = .tintColor
            resendTimer?.invalidate()
        }
        resendCell.contentConfiguration = content
    }
}

// MARK: - Birthday

/// The date of birth the server checks the minimum age against (13; 16 in
/// some countries). Never shown on the profile.
final class BirthdayViewController: SignUpStepViewController {
    var onContinue: ((DateComponents) -> Void)?
    private let picker = UIDatePicker()

    init() {
        super.init(
            emoji: "\u{1F382}", title: "When\u{2019}s Your Birthday?",
            subtitle: "It won\u{2019}t be shown on your profile.", buttonTitle: "Continue"
        )
    }

    override func viewDidLoad() {
        picker.datePickerMode = .date
        picker.preferredDatePickerStyle = .wheels
        picker.maximumDate = Date()
        picker.minimumDate = Calendar.current.date(byAdding: .year, value: -120, to: Date())
        // Opens on an adult's year rather than today, which no one was born on.
        picker.date = Calendar.current.date(byAdding: .year, value: -20, to: Date()) ?? Date()
        picker.accessibilityIdentifier = "signup.birthday"
        let cell = UITableViewCell()
        cell.selectionStyle = .none
        picker.constrain(in: cell.contentView) { parent in
            picker.leadingAnchor.constraint(equalTo: parent.leadingAnchor)
            picker.trailingAnchor.constraint(equalTo: parent.trailingAnchor)
            picker.topAnchor.constraint(equalTo: parent.topAnchor)
            picker.bottomAnchor.constraint(equalTo: parent.bottomAnchor)
        }
        rows = [cell]
        super.viewDidLoad()
    }

    override func primaryTapped() {
        onContinue?(Calendar.current.dateComponents([.year, .month, .day], from: picker.date))
    }
}

// MARK: - Consent

/// What agreeing means, in plain words, and the two choices that are the
/// person's (GDPR Art. 7): marketing and analytics, both off until turned on.
/// Processing the data the service needs is what "Agree" agrees to.
final class ConsentViewController: SignUpStepViewController {
    var onAgree: ((_ marketing: Bool, _ analytics: Bool) -> Void)?
    var onOpenPolicy: (() -> Void)?
    private let marketing = UISwitch()
    private let analytics = UISwitch()

    init() {
        super.init(
            emoji: "\u{1F6E1}\u{FE0F}", title: "Your Data",
            subtitle: "We use your data to run your account and show you posts. Choose what else you allow — you can change it in Settings.",
            buttonTitle: "Agree and Continue"
        )
    }

    override func viewDidLoad() {
        rows = [
            toggleRow("Marketing emails", detail: "News and offers from us.", toggle: marketing, id: "signup.marketing"),
            toggleRow("Analytics", detail: "Usage data that helps us improve the app.", toggle: analytics, id: "signup.analytics"),
        ]
        // The policy's page (#1811), or no row while it has no address yet.
        if onOpenPolicy != nil {
            trailingRows = [makeLinkCell(title: "Read the Privacy Policy")]
            onTrailingRowSelected = { [weak self] _ in self?.onOpenPolicy?() }
        }
        super.viewDidLoad()
    }

    private func toggleRow(_ title: String, detail: String, toggle: UISwitch, id: String) -> UITableViewCell {
        let cell = UITableViewCell()
        cell.selectionStyle = .none
        var content = UIListContentConfiguration.subtitleCell()
        content.text = title
        content.secondaryText = detail
        content.secondaryTextProperties.color = .secondaryLabel
        cell.contentConfiguration = content
        toggle.isOn = false
        toggle.accessibilityIdentifier = id
        cell.accessoryView = toggle
        return cell
    }

    override func primaryTapped() {
        onAgree?(marketing.isOn, analytics.isOn)
    }
}

// MARK: - Profile

/// The new account's profile: a handle checked as it's typed, and a name.
final class ProfileSetupViewController: SignUpStepViewController {
    var onCreate: ((_ handle: String, _ displayName: String) -> Void)?
    private let setup: any AccountProfileSetup
    private static let rule = "3–30 letters, numbers, dots or underscores"
    /// What the check says of the name stands under it (#3185).
    private let handleField = FormField(.init(
        name: "Username", prefix: "@", placeholder: "username", helper: rule,
        keyboard: .init(content: .username, capitals: .none, corrects: false, returnKey: .next), ground: .row
    ))
    private let nameField = FormField(.init(
        name: "Name", placeholder: "Name (optional)",
        keyboard: .init(content: .name, returnKey: .done), ground: .row
    ))
    private lazy var handleCell = FormFieldCell(handleField)
    private var check: HandleCheck?
    private var checking: Task<Void, Never>?

    private let suggestedName: String?

    /// `finishing`: the account exists already — a sign-up that stopped
    /// here is picked up at the next sign-in.
    init(setup: any AccountProfileSetup, suggestedName: String? = nil, finishing: Bool = false) {
        self.setup = setup
        self.suggestedName = suggestedName
        super.init(
            emoji: "\u{1F44B}", title: finishing ? "Finish Setting Up" : "Choose a Username",
            subtitle: finishing
                ? "Your account has no profile yet. Choose a username to finish."
                : "It\u{2019}s how people find you. You can change it later.",
            buttonTitle: finishing ? "Done" : "Create Account"
        )
    }

    override func viewDidLoad() {
        handleField.inputIdentifier = "signup.handle"
        handleField.onChange = { [weak self] _ in self?.handleChanged() }
        handleField.onReturn = { [weak self] in self?.nameField.focus() }
        nameField.inputIdentifier = "signup.name"
        nameField.text = suggestedName ?? ""
        rows = [handleCell, FormFieldCell(nameField)]
        super.viewDidLoad()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        focusAlongTransition(handleField)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        handleField.focus()
    }

    private var handle: String {
        handleField.text.trimmingCharacters(in: .whitespaces)
    }

    override var canContinue: Bool {
        switch check {
        case .available, .unknown: true
        default: false
        }
    }

    /// Asked a beat after the last keystroke, never for every letter.
    private func handleChanged() {
        check = nil
        renderStatus()
        refreshButton()
        checking?.cancel()
        let typed = handle
        guard !typed.isEmpty else { return }
        checking = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, let self else { return }
            // Asked (#1775): the row wears the kit's loader, after its grace,
            // until the answer.
            handleCell.accessoryView = RowBusyView()
            let answer = await setup.checkHandle(typed)
            guard !Task.isCancelled, handle == typed else { return }
            check = answer
            renderStatus()
            refreshButton()
        }
    }

    private func renderStatus() {
        handleCell.accessoryView = nil
        handleField.helper = if case .unknown? = check { "Couldn\u{2019}t check this username right now" } else { Self.rule }
        switch check {
        case .available(let normalized):
            handleField.confirmation = "@\(normalized) is available"
        case .taken:
            handleField.error = "That username is taken"
        case .invalid(let reason):
            handleField.error = reason
        case .unknown, nil:
            handleField.error = nil
            handleField.confirmation = nil
        }
    }

    override func primaryTapped() {
        guard canContinue else { return }
        let name = nameField.text.trimmingCharacters(in: .whitespaces)
        onCreate?(handle, name)
    }

}

/// The account already exists: there is no way back past it, working or not —
/// the form's bar leads with ? there (#2022).
extension ProfileSetupViewController: AuthFormStep {
    var offersWayBack: Bool { false }
}
