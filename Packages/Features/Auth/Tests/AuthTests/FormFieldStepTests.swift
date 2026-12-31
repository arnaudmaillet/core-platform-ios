import AuthInterface
import DesignSystem
import Testing
import TestSupport
import UIKit
@testable import Auth

/// The sign-in steps on the app's one form field (#3185): what a step says of
/// the words stands under them.
@MainActor
struct FormFieldStepTests {
    private struct Setup: AccountProfileSetup {
        let answer: HandleCheck
        func hasProfile(_ account: PendingAccount) async -> Bool { false }
        func checkHandle(_ handle: String) async -> HandleCheck { answer }
        func createProfile(for account: PendingAccount, handle: String, displayName: String) async throws {}
    }

    private static func labels(in view: UIView) -> [String] {
        ((view as? UILabel)?.text).map { [$0] } ?? view.subviews.flatMap(labels)
    }

    private func shown(_ step: UIViewController) -> UIWindow {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 700))
        window.rootViewController = step
        window.isHidden = false
        window.layoutIfNeeded()
        return window
    }

    @Test(arguments: [
        (HandleCheck.available(normalized: "nora"), "@nora is available", true),
        (.taken, "That username is taken", false),
        (.invalid(reason: "Too short"), "Too short", false),
        (.unknown, "Couldn\u{2019}t check this username right now", true),
    ])
    func theAnswerAboutAUsernameStandsUnderIt(answer: HandleCheck, words: String, goesOn: Bool) async throws {
        let step = ProfileSetupViewController(setup: Setup(answer: answer), suggestedName: "Nora")
        let window = shown(step)
        defer { window.isHidden = true }
        let handle = try #require(TypedInput("Username", in: step.view))
        let row = try #require(step.rows.first)
        #expect(Self.labels(in: row).contains("3\u{2013}30 letters, numbers, dots or underscores"))
        #expect(!step.primaryButton.isEnabled)
        handle.type("nora")
        try #require(await settle { Self.labels(in: row).contains(words) })
        #expect(step.primaryButton.isEnabled == goesOn)
        #expect(step.trailingRows.isEmpty, "said twice")
        // The next letter takes the answer away until it is checked again.
        handle.type("n", after: true)
        #expect(!Self.labels(in: row).contains(words))
        #expect(!step.primaryButton.isEnabled)
        #expect(TypedInput("Name", in: step.view)?.text == "Nora")
    }

    /// A wrong code is said under its field, which is empty and ready for the
    /// next one; no alert.
    @Test func aWrongCodeIsSaidUnderItsField() throws {
        let code = VerificationCodeViewController(destination: "nora@example.com", resendAfter: 0)
        let second = SecondStepViewController()
        for (step, error, clear) in [
            (code as SignUpStepViewController, AuthError.invalidCode, code.clearCode),
            (second, .wrongSecondStepCode, second.clearCode),
        ] {
            let window = shown(step)
            defer { window.isHidden = true }
            let field = try #require(TypedInput("Code", in: step.view))
            field.type("482 913")
            #expect(field.text == "482913")
            let played = HapticRecorder.recording { step.present(error: error) }
            #expect(played == [.error])
            clear()
            #expect(step.presentedViewController == nil)
            #expect(Self.labels(in: step.rows[0]).contains(AuthMessages.message(for: error)))
            #expect(field.text.isEmpty)
            field.type("1")
            #expect(!Self.labels(in: step.rows[0]).contains(AuthMessages.message(for: error)))
        }
    }

    /// Six digits go on their own; a backup code is typed in its own field,
    /// its dash put back, and waits for Continue.
    @Test func aBackupCodeHasItsOwnField() throws {
        let step = SecondStepViewController()
        var sent: [String] = []
        step.onSubmit = { sent.append($0) }
        let window = shown(step)
        defer { window.isHidden = true }
        let digits = try #require(TypedInput("Code", in: step.view))
        let backup = try #require(TypedInput("Backup code", in: step.view))
        #expect(digits.isShown && !backup.isShown)
        digits.type("12")
        step.onTrailingRowSelected?(0)
        #expect(!digits.isShown && backup.isShown)
        #expect(digits.text.isEmpty)
        backup.type("ABCDE12345")
        #expect(backup.text == "abcde-12345")
        #expect(sent.isEmpty)
        #expect(step.primaryButton.isEnabled)
        step.primaryTapped()
        #expect(sent == ["abcde-12345"])
    }

    /// The number is grouped as its country writes it, after its prefix.
    @Test func aPhoneNumberIsGroupedAsItIsTyped() throws {
        let step = PhoneAuthViewController()
        let window = shown(step)
        defer { window.isHidden = true }
        let number = try #require(TypedInput("Phone number", in: step.view))
        let country = CountryDialCode.deviceDefault
        let digits = String(repeating: "6", count: country.maxNationalDigits)
        number.type(digits + "99")
        #expect(number.text == country.format(digits))
        #expect(Self.labels(in: step.view).contains(country.prefix))
        #expect(step.debugContinueButton.isEnabled)
    }
}
