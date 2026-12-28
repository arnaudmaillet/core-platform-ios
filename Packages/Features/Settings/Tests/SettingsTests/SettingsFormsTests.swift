import CoreStorage
import DesignSystem
import Foundation
import TestSupport
import Testing
import UIKit
@testable import ProfileData
@testable import Settings

/// What the forms of Settings ask of the keyboard and do with what is typed
/// (#3185): the same before and after they share one field.
@MainActor
@Suite(.timeLimit(.minutes(10)))
struct SettingsFormsTests {
    // MARK: - Contact

    private final class Changer: ContactChanging, @unchecked Sendable {
        var sent: [String] = []
        var codes: [String] = []
        var sendFailure: ContactChangeError?
        var changeFailure: ContactChangeError? = .wrongCode

        func sendContactCode(_ kind: ContactKind, to destination: String) async throws -> ContactChallenge {
            sent.append(destination)
            if let sendFailure { throw sendFailure }
            return ContactChallenge(id: "c", kind: kind, destination: destination, resendAfter: 30)
        }

        func changeContact(_ challenge: ContactChallenge, code: String) async throws -> String {
            codes.append(code)
            if let changeFailure { throw changeFailure }
            return challenge.destination
        }
    }

    private func contact(_ kind: ContactKind, _ changer: Changer = Changer()) -> ChangeContactViewController {
        let screen = ChangeContactViewController(
            kind: kind, current: kind == .email ? "demo@example.com" : nil, changer: changer, stepUp: nil
        ) { _ in }
        screen.loadViewIfNeeded()
        return screen
    }

    @Test func anAddressAsksForItsKeyboardAndItsFilling() throws {
        let email = try #require(TypedInput("New email address", in: contact(.email).view)?.field)
        #expect(email.keyboardType == .emailAddress)
        #expect(email.textContentType == .emailAddress)
        #expect(email.autocapitalizationType == .none)
        #expect(email.autocorrectionType == .no)
        #expect(email.placeholder == "you@example.com")
        let phone = try #require(TypedInput("New phone number", in: contact(.phone).view)?.field)
        #expect(phone.keyboardType == .phonePad)
        #expect(phone.textContentType == .telephoneNumber)
    }

    @Test func sendCodeWaitsForAnotherAddress() throws {
        let screen = contact(.email)
        let address = try #require(TypedInput("New email address", in: screen.view))
        let send = { screen.navigationItem.rightBarButtonItem?.isEnabled }
        #expect(send() == false)
        address.type("nora@example")
        #expect(send() == false)
        address.type("Demo@Example.com ")
        #expect(send() == false, "the address on the account")
        address.type("Nora@Example.com ")
        #expect(send() == true)
        #expect(address.text == "Nora@Example.com ", "what is typed stays as it is typed")
    }

    /// The code step: iOS may fill it, only its digits stay, the sixth sends
    /// it, and a refusal empties it.
    @Test func sixDigitsConfirmByThemselvesAndARefusalEmptiesThem() async throws {
        let changer = Changer()
        let screen = contact(.email, changer)
        let address = try #require(TypedInput("New email address", in: screen.view))
        address.type("nora@example.com")
        let send = try #require(screen.navigationItem.rightBarButtonItem)
        send.primaryAction?.performWithSender(send, target: nil)
        #expect(await settle { screen.phase != .address })
        #expect(changer.sent == ["nora@example.com"])

        let code = try #require(TypedInput("Code", in: screen.view))
        let field = try #require(code.field)
        #expect(code.isShown && !address.isShown)
        #expect(field.keyboardType == .numberPad)
        #expect(field.textContentType == .oneTimeCode)
        code.type("48a2 9")
        #expect(code.text == "4829")
        #expect(changer.codes.isEmpty)
        code.type("482 913")
        #expect(await settle { changer.codes == ["482913"] })
        #expect(await settle { code.text.isEmpty })
    }

    /// The caret goes from the address to the code by itself, and back.
    @Test func theCaretFollowsTheStep() async throws {
        let screen = contact(.email)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        window.isHidden = false
        window.addSubview(screen.view)
        screen.view.frame = window.bounds
        defer {
            screen.view.endEditing(true)
            screen.view.removeFromSuperview()
            window.isHidden = true
        }
        let address = try #require(TypedInput("New email address", in: screen.view)?.field)
        let code = try #require(TypedInput("Code", in: screen.view)?.field)
        // No system keyboard: it would rise in every window of the tests.
        address.inputView = UIView()
        code.inputView = UIView()
        screen.viewDidAppear(false)
        #expect(address.isFirstResponder)
        try #require(TypedInput("New email address", in: screen.view)).type("nora@example.com")
        let send = try #require(screen.navigationItem.rightBarButtonItem)
        send.primaryAction?.performWithSender(send, target: nil)
        #expect(await settle { screen.phase != .address })
        #expect(await settle { code.isFirstResponder }, "the address kept it: \(address.isFirstResponder)")
    }

    /// What is wrong with the address or the code is said under it, and leaves
    /// with the first correction; the rest keeps its alert.
    @Test func aRefusedCodeIsSaidUnderIt() async throws {
        let changer = Changer()
        changer.sendFailure = .addressTaken
        let screen = contact(.email, changer)
        let address = try #require(TypedInput("New email address", in: screen.view))
        address.type("nora@example.com")
        let send = try #require(screen.navigationItem.rightBarButtonItem)
        send.primaryAction?.performWithSender(send, target: nil)
        let taken = ChangeContactViewController.failureMessage(ContactChangeError.addressTaken, kind: .email)
        #expect(await settle { Self.shows(taken, in: screen.view) })
        #expect(address.view.accessibilityHint == taken)
        address.type("nora.martin@example.com")
        #expect(!Self.shows(taken, in: screen.view))
        #expect(Self.shows(ChangeContactViewController.addressFooter(.email), in: screen.view))

        for error in [ContactChangeError.wrongCode, .addressTaken, .rateLimited, .unreachable] {
            #expect(ChangeContactViewController.isAboutTheField(error))
        }
        #expect(!ChangeContactViewController.isAboutTheField(ContactChangeError.stepUpRequired))
        #expect(!ChangeContactViewController.isAboutTheField(URLError(.notConnectedToInternet)))
    }

    @Test func aCodesOwnRefusalIsNotAToast() {
        #expect(SupervisionCopy.codeError(SupervisionError.invalidCode) == "This code isn't valid or has expired.")
        #expect(SupervisionCopy.codeError(SupervisionError.ownCode) != nil)
        #expect(SupervisionCopy.codeError(SupervisionError.tooManyAttempts) != nil)
        #expect(SupervisionCopy.codeError(SupervisionError.alreadyLinked) == nil)
        #expect(SupervisionCopy.codeError(SupervisionError.ageDoesNotFit) == nil)
        #expect(SupervisionCopy.codeError(URLError(.notConnectedToInternet)) == nil)
    }

    // MARK: - Two-step

    private actor TwoStep: TwoStepManaging {
        private(set) var codes: [String] = []
        func startTwoStepEnrollment() async throws -> TwoStepEnrollment {
            TwoStepEnrollment(secret: "JBSWY3DPEHPK3PXP", otpauthURI: "otpauth://totp/x", expiresIn: 600)
        }
        func confirmTwoStepEnrollment(code: String) async throws -> BackupCodes {
            codes.append(code)
            throw TwoStepError.wrongCode
        }
        func disableTwoStep() async throws {}
        func regenerateBackupCodes() async throws -> BackupCodes { BackupCodes(codes: [], sessionsSignedOut: 0) }
    }

    private struct NoStepUp: CredentialStepUp {
        func stepUp(code: String) async throws {}
        func sendReconfirmationCode() async throws -> Reconfirmation {
            Reconfirmation(challengeID: "c", destination: "demo@example.com")
        }
        func reconfirm(_ reconfirmation: Reconfirmation, code: String) async throws -> ReconfirmationStep { .done }
        func completeReconfirmation(secondStepCode: String) async throws {}
    }

    private func twoStep(_ manager: TwoStep) -> TwoStepEnrollmentViewController {
        let screen = TwoStepEnrollmentViewController(
            model: TwoStepEnrollmentModel(manager: manager), manager: manager, stepUp: NoStepUp()
        ) { _ in }
        screen.loadViewIfNeeded()
        return screen
    }

    @Test func theAuthenticatorsCodeWaitsForItsSecretThenForSixDigits() async throws {
        let manager = TwoStep()
        let screen = twoStep(manager)
        let code = try #require(TypedInput("Code from your authenticator app", in: screen.view))
        let field = try #require(code.field)
        #expect(!field.isEnabled, "typed before there is anything to type a code for")
        #expect(await settle { field.isEnabled })
        #expect(field.keyboardType == .numberPad)
        #expect(field.textContentType == .oneTimeCode)
        #expect(Self.button("Paste", in: screen.view) != nil)

        let turnOn = { screen.navigationItem.rightBarButtonItem }
        code.type("48291")
        #expect(turnOn()?.isEnabled == false)
        code.type("482 913 77")
        #expect(code.text == "482913")
        #expect(turnOn()?.isEnabled == true)
        #expect(await manager.codes.isEmpty, "the sixth digit turned two-step on by itself")
    }

    // MARK: - Supervision

    private final class Supervisions: SupervisionManaging, @unchecked Sendable {
        var accepted: [String] = []
        func supervisions() async throws -> [Supervision] { [] }
        func createSupervisionInvite(as role: SupervisionRole) async throws -> SupervisionInvite {
            throw SupervisionError.notFound
        }
        func acceptSupervisionInvite(code: String) async throws -> Supervision {
            accepted.append(code)
            throw SupervisionError.invalidCode
        }
        func endSupervision(with otherAccountID: String) async throws -> [Supervision] { [] }
    }

    @Test func anInviteCodeIsLinkedByReturnAndKeptWhenRefused() async throws {
        let manager = Supervisions()
        let screen = SupervisionAcceptViewController(
            model: SupervisionAcceptModel(manager: manager, viewerRole: .supervisor)
        ) { _, _ in }
        screen.loadViewIfNeeded()
        let code = try #require(TypedInput("Invite code", in: screen.view))
        let field = try #require(code.field)
        #expect(field.autocapitalizationType == .allCharacters)
        #expect(field.autocorrectionType == .no)
        #expect(field.spellCheckingType == .no)
        #expect(field.smartDashesType == .no)
        #expect(field.returnKeyType == .go)
        #expect(field.placeholder == "XXXXX-XXXXX")

        code.type("k7m2q-9xrt")
        #expect(screen.navigationItem.rightBarButtonItem?.isEnabled == false)
        code.pressReturn()
        #expect(field.isEnabled, "an unfinished code was sent")
        code.type("k7m2q-9xrtd")
        #expect(screen.navigationItem.rightBarButtonItem?.isEnabled == true)
        code.pressReturn()
        #expect(!field.isEnabled, "typed in while it is linking")
        #expect(await settle { field.isEnabled })
        #expect(manager.accepted == ["K7M2Q9XRTD"])
        #expect(code.text == "k7m2q-9xrtd")
    }

    // MARK: - Muted words

    @Test func returnMutesTheWordAndEmptiesTheField() async throws {
        var stored = ["spam"]
        let screen = MutedTermsViewController(configuration: .init(
            title: "Muted Words", placeholder: "Add a word or phrase", footer: "",
            normalize: MediaCommentPreferences.normalizedKeyword, display: { $0 },
            read: { stored }, write: { stored = $0 }
        ))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        window.addSubview(screen.view)
        defer { screen.view.removeFromSuperview() }
        screen.view.frame = window.bounds
        screen.view.layoutIfNeeded()
        var input: TypedInput?
        #expect(await settle {
            screen.view.layoutIfNeeded()
            input = TypedInput(firstIn: screen.view)
            return input != nil
        })
        let word = try #require(input)
        let field = try #require(word.field)
        #expect(field.autocapitalizationType == .none)
        #expect(field.autocorrectionType == .no)
        #expect(field.returnKeyType == .done)
        #expect(field.clearButtonMode == .whileEditing)
        #expect(field.placeholder == "Add a word or phrase")

        word.type("  Spoiler ")
        word.pressReturn()
        #expect(stored == ["spoiler", "spam"])
        #expect(word.text.isEmpty)
        word.type("SPAM")
        word.pressReturn()
        word.type("   ")
        word.pressReturn()
        #expect(stored == ["spoiler", "spam"], "a word muted twice, or an empty one")
        #expect(word.text.isEmpty)
    }

    // MARK: - Appeal

    @Test func anAppealStopsAtItsLimitAndSendWaitsForWords() throws {
        let screen = AppealComposerViewController(intro: "Tell us why.") { _ in Date() }
        screen.loadViewIfNeeded()
        let words = try #require(TypedInput("Your appeal", in: screen.view))
        #expect(words.textView?.isEditable == true)
        let send = { screen.navigationItem.rightBarButtonItem?.isEnabled }
        #expect(send() == false)
        words.type("  \n ")
        #expect(send() == false)
        let longest = String(repeating: "a", count: AppealComposerViewController.maximumLength)
        words.type(longest)
        #expect(send() == true)
        words.type("b", after: true)
        #expect(words.text == longest)
        #expect(send() == true)
        // An appeal is never sent without its end: too long a paste is
        // refused whole.
        words.type("My reasons.")
        words.type(longest, after: true)
        #expect(words.text == "My reasons.")
    }

    // MARK: - Reading

    private static func shows(_ words: String, in view: UIView) -> Bool {
        if view.isHidden { return false }
        if let label = view as? UILabel, label.text == words { return true }
        return view.subviews.contains { Self.shows(words, in: $0) }
    }

    private static func button(_ name: String, in view: UIView) -> UIButton? {
        if let button = view as? UIButton, button.accessibilityLabel == name { return button }
        return view.subviews.lazy.compactMap { Self.button(name, in: $0) }.first
    }
}
