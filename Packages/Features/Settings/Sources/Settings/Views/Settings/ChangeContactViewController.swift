import DesignSystem
import ProfileData
import UIKit

/// Settings → Account → Email / Phone (#393, backend #651): the new address,
/// a code sent there, then the change.
///
/// The change is takeover-prone, so the server wants a recent proof of the
/// holder: when it asks (`stepUpRequired`), the holder confirms it's them
/// (a code to the account's address, #840) and the same code is sent again — the viewer types nothing twice. The address on
/// file before is told by the server. Not optimistic: Account shows the new
/// address once the server has it, verified (the code proved it).
package final class ChangeContactViewController: UIViewController {
    package enum Phase: Equatable {
        case address
        case code(ContactChallenge)
    }

    private let kind: ContactKind
    private let current: String?
    private let changer: any ContactChanging
    private let stepUp: (any CredentialStepUp)?
    private let onChanged: (String) -> Void
    package private(set) var phase: Phase = .address {
        didSet { render() }
    }
    private var isWorking = false {
        didSet { render() }
    }
    private var resendAvailableAt = Date()
    /// Whether the work under way is the primary action's — Send Code or
    /// Confirm, whose word becomes the loader (#1775) — not a resend.
    private var primaryAtWork = false
    /// What the primary item shows: its word, or "" for the loader.
    private var shownPrimary = "Send Code"

    private let promptLabel = UILabel()
    private lazy var addressField = FormField(.init(
        name: kind == .email ? "New email address" : "New phone number",
        placeholder: kind == .email ? "you@example.com" : "+33 6 12 34 56 78",
        helper: Self.addressFooter(kind),
        keyboard: .init(
            type: kind == .email ? .emailAddress : .phonePad,
            content: kind == .email ? .emailAddress : .telephoneNumber,
            capitals: .none, corrects: false
        )
    ))
    private let codeField = FormField(.init(kind: .code(.digits(6)), name: "Code", placeholder: "6-digit code"))
    private lazy var resendButton = UIButton(configuration: .plain(), primaryAction: UIAction { [weak self] _ in self?.resend() })
    private lazy var editAddressButton = UIButton(configuration: .plain(), primaryAction: UIAction { [weak self] _ in
        guard let self else { return }
        phase = .address
        addressField.focus()
    })
    private var resendTimer: Timer?

    package init(
        kind: ContactKind, current: String?, changer: any ContactChanging,
        stepUp: (any CredentialStepUp)?, onChanged: @escaping (String) -> Void
    ) {
        self.kind = kind
        self.current = current
        self.changer = changer
        self.stepUp = stepUp
        self.onChanged = onChanged
        super.init(nibName: nil, bundle: nil)
        title = kind == .email ? "Email" : "Phone"
        hidesBottomBarWhenPushed = true
    }

    @available(*, unavailable)
    package required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - Words

    package static func addressPrompt(_ kind: ContactKind, current: String?) -> String {
        let noun = kind == .email ? "email address" : "phone number"
        guard let current, !current.isEmpty else { return "Enter your \(noun)." }
        return "Your \(noun) is \(current). Enter the new one."
    }

    package static func addressFooter(_ kind: ContactKind) -> String {
        kind == .email
            ? "We'll send a code to the new address. You'll sign in with it, and your current address is told about the change."
            : "We'll text a code to the new number. Include the country code, like +33 or +1. Your current contact is told about the change."
    }

    package static func codePrompt(_ challenge: ContactChallenge) -> String {
        "Enter the 6-digit code sent to \(challenge.destination)."
    }

    package static func failureMessage(_ error: Error, kind: ContactKind) -> String {
        let noun = kind == .email ? "email address" : "phone number"
        switch error as? ContactChangeError {
        case .wrongCode: return "That code didn't work. Check it, or ask for a new one."
        case .addressTaken: return "This \(noun) belongs to another account."
        case .rateLimited: return "Too many codes for this \(noun). Wait a few minutes, then try again."
        case .unreachable: return kind == .email
            ? "We can't send a code to this address. Check it and try again."
            : "We can't text this number. Check it, including the country code."
        case .stepUpRequired: return "For your security, confirm it's you again, then try once more."
        default: return "Couldn't change your \(noun). Check your connection and try again."
        }
    }

    /// What the typed address or code is answerable for is said under it. The
    /// rest (the network, the proof of who it is) has nothing to correct there.
    package static func isAboutTheField(_ error: Error) -> Bool {
        switch error as? ContactChangeError {
        case .wrongCode, .addressTaken, .rateLimited, .unreachable: true
        default: false
        }
    }

    // MARK: - Layout

    package override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = .systemGroupedBackground
        navigationItem.rightBarButtonItem = primaryItem(title: "Send Code")

        promptLabel.numberOfLines = 0
        promptLabel.adjustsFontForContentSizeCategory = true
        promptLabel.font = .appFont(forTextStyle: .body)
        // On the typed words' line.
        let prompt = UIStackView(arrangedSubviews: [promptLabel])
        prompt.isLayoutMarginsRelativeArrangement = true
        prompt.insetsLayoutMarginsFromSafeArea = false
        prompt.layoutMargins = UIEdgeInsets(top: 0, left: FormField.textInset, bottom: 0, right: FormField.textInset)

        addressField.onChange = { [weak self] _ in self?.render() }
        codeField.onChange = { [weak self] _ in self?.codeChanged() }
        editAddressButton.configuration?.title = kind == .email ? "Use a Different Address" : "Use a Different Number"

        let page = FormScrollView()
        page.install(on: view)
        let stack = UIStackView(arrangedSubviews: [prompt, addressField, codeField, resendButton, editAddressButton])
        stack.axis = .vertical
        stack.spacing = Spacing.md
        stack.translatesAutoresizingMaskIntoConstraints = false
        page.addSubview(stack)
        let margins = view.layoutMarginsGuide
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: page.contentLayoutGuide.topAnchor, constant: Spacing.lg),
            stack.bottomAnchor.constraint(equalTo: page.contentLayoutGuide.bottomAnchor, constant: -Spacing.lg),
            stack.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
        ])
        render()
    }

    package override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        activeField.focus()
    }

    /// Leaving for good: the countdown has nothing left to update.
    package override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isMovingFromParent || navigationController == nil { resendTimer?.invalidate() }
    }

    private var activeField: FormField {
        if case .code = phase { return codeField }
        return addressField
    }

    private var address: String? {
        ContactAddress.normalized(addressField.text, kind: kind)
    }

    private var code: String { codeField.text }

    private func render() {
        guard isViewLoaded else { return }
        switch phase {
        case .address:
            promptLabel.text = Self.addressPrompt(kind, current: current)
            addressField.isHidden = false
            codeField.isHidden = true
            resendButton.isHidden = true
            editAddressButton.isHidden = true
            showPrimary(title: "Send Code")
            if !primaryBusy { ownTrailingBarItems.first?.isEnabled = address != nil && address != current && !isWorking }
        case .code(let challenge):
            promptLabel.text = Self.codePrompt(challenge)
            addressField.isHidden = true
            codeField.isHidden = false
            resendButton.isHidden = false
            editAddressButton.isHidden = false
            showPrimary(title: "Confirm")
            if !primaryBusy { ownTrailingBarItems.first?.isEnabled = code.count == 6 && !isWorking }
            updateResend()
        }
        navigationItem.hidesBackButton = isWorking
        view.isUserInteractionEnabled = !isWorking
    }

    // MARK: - Actions

    /// The primary action — Send Code, then Confirm — one identifier for
    /// both words, so a new word is a new item the bar morphs to (#1679,
    /// R3), never a title changed in place.
    package static let primaryID = "settings.changeContact.primary"

    private func primaryItem(title: String) -> UIBarButtonItem {
        BarItems.title(id: Self.primaryID, title: title, prominent: true) { [weak self] in
            self?.primaryTapped()
        }
    }

    private var primaryBusy: Bool { isWorking && primaryAtWork }

    /// The primary word, or — at work (#1775) — the kit's loader under the
    /// same identifier, which the bar morphs to and back.
    private func showPrimary(title: String) {
        let shown = primaryBusy ? "" : title
        guard shownPrimary != shown else { return }
        shownPrimary = shown
        let item = primaryBusy
            ? BarItems.busy(id: Self.primaryID, label: title == "Confirm" ? "Confirming" : "Sending code")
            : primaryItem(title: title)
        setOwnTrailingBarItems([item], animated: view.window != nil)
    }

    @objc private func primaryTapped() {
        switch phase {
        case .address: sendCode()
        case .code(let challenge): confirm(challenge)
        }
    }

    private func codeChanged() {
        render()
        if case .code(let challenge) = phase, code.count == 6 { confirm(challenge) }
    }

    private func sendCode() {
        guard let address, !isWorking else { return }
        addressField.error = nil
        primaryAtWork = true
        isWorking = true
        Task { [weak self] in
            guard let self else { return }
            do {
                let challenge = try await changer.sendContactCode(kind, to: address)
                isWorking = false
                startResendCountdown(challenge.resendAfter)
                codeField.text = ""
                codeField.error = nil
                phase = .code(challenge)
                codeField.focus()
            } catch {
                isWorking = false
                present(error)
            }
        }
    }

    private func resend() {
        guard case .code(let challenge) = phase, Date() >= resendAvailableAt, !isWorking else { return }
        codeField.error = nil
        primaryAtWork = false
        isWorking = true
        Task { [weak self] in
            guard let self else { return }
            do {
                let fresh = try await changer.sendContactCode(kind, to: challenge.destination)
                isWorking = false
                startResendCountdown(fresh.resendAfter)
                phase = .code(fresh)
            } catch {
                isWorking = false
                present(error)
            }
        }
    }

    /// The change itself. A step-up the server asks for comes first, then the
    /// same code goes again.
    private func confirm(_ challenge: ContactChallenge) {
        guard code.count == 6, !isWorking else { return }
        codeField.error = nil
        let code = code
        primaryAtWork = true
        isWorking = true
        Task { [weak self] in
            guard let self else { return }
            do {
                let stored = try await changer.changeContact(challenge, code: code)
                isWorking = false
                onChanged(stored)
            } catch ContactChangeError.stepUpRequired {
                isWorking = false
                confirmItsYou(then: challenge)
            } catch {
                isWorking = false
                codeField.text = ""
                render()
                present(error)
            }
        }
    }

    private func confirmItsYou(then challenge: ContactChallenge) {
        guard let stepUp else { return present(ContactChangeError.stepUpRequired) }
        StepUpPrompt.present(
            on: self,
            message: kind == .email
                ? "To change your email address, confirm it's you."
                : "To change your phone number, confirm it's you.",
            actionTitle: "Continue",
            stepUp: stepUp,
            onVerified: { [weak self] in self?.confirm(challenge) },
            onFailure: { [weak self] error in self?.present(error) }
        )
    }

    private func startResendCountdown(_ delay: TimeInterval) {
        resendAvailableAt = Date().addingTimeInterval(delay)
        resendTimer?.invalidate()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateResend() }
        }
        RunLoop.main.add(timer, forMode: .common)
        resendTimer = timer
    }

    private func updateResend() {
        let remaining = Int(ceil(resendAvailableAt.timeIntervalSinceNow))
        resendButton.configuration?.title = remaining > 0 ? "Resend Code in \(remaining)s" : "Resend Code"
        resendButton.isEnabled = remaining <= 0
        if remaining <= 0 { resendTimer?.invalidate() }
    }

    private func present(_ error: Error) {
        let message = Self.failureMessage(error, kind: kind)
        if Self.isAboutTheField(error) {
            activeField.error = message
            return
        }
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }
}

// MARK: - How it is left (#1144)

extension ChangeContactViewController: StackScreen {
    /// Its back button is hidden while a change is at work.
    package var leaving: ScreenLeaving { .nativeBack(unlessHiddenIn: navigationItem) }
}
