import Connect
import Foundation
import Testing
@testable import ProfileData
@testable import Settings

/// Settings → Account → Delete Account (#386): the 30-day window, what the
/// screen says before and after a request, and that a request goes out once.
@MainActor
struct DeleteAccountTests {
    private static let today = Date(timeIntervalSince1970: 1_790_000_000)
    private static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    @Test func deletionIsPermanentThirtyDaysLater() {
        let permanent = AccountDeletionPolicy.permanentDate(requestedAt: Self.today, calendar: Self.utc)
        #expect(Self.utc.dateComponents([.day], from: Self.today, to: permanent).day == 30)
    }

    @Test func withNoRequestTheButtonIsOffered() async {
        let model = DeleteAccountViewModel(lifecycle: StubLifecycle(), now: { Self.today })
        await model.load()
        #expect(model.phase == .ready(permanentOn: AccountDeletionPolicy.permanentDate(requestedAt: Self.today)))
    }

    @Test func anEarlierRequestIsShownInsteadOfTheButton() async {
        let earlier = Self.today.addingTimeInterval(-5 * 86_400)
        let model = DeleteAccountViewModel(lifecycle: StubLifecycle(requestedAt: earlier), now: { Self.today })
        await model.load()
        #expect(model.phase == .requested(on: earlier, permanentOn: AccountDeletionPolicy.permanentDate(requestedAt: earlier)))
    }

    /// A GDPR read that got no answer is a failure with a retry, never the
    /// button: the app doesn't know whether a deletion is already pending,
    /// so the viewer is not offered one on a guess.
    @Test func anUnansweredReadIsAFailureNotTheButton() async {
        let stub = StubLifecycle(readError: .transport(message: "offline"))
        let model = DeleteAccountViewModel(lifecycle: stub, now: { Self.today })
        await model.load()
        #expect(model.phase == .failed)
        let layout = DeleteAccountViewController.layout(phase: model.phase, checklist: nil, offersDataExport: false, canCancel: false)
        #expect(layout.last?.1 == [.retry])
        #expect(layout.allSatisfy { !$0.1.contains(.delete) })
        #expect(DeleteAccountViewController.footer(for: .failed)?.contains("try again") == true)

        await stub.setReadError(nil)
        var phases: [DeleteAccountViewModel.Phase] = []
        model.onChange = { phases.append(model.phase) }
        await model.load()
        #expect(phases == [.loading, .ready(permanentOn: AccountDeletionPolicy.permanentDate(requestedAt: Self.today))])
    }

    /// What gets deleted names the account's profiles and what is left in the
    /// wallet (#402), and falls back to the general wording when unread.
    /// A deployment that refuses the GDPR read (doesn't serve it, won't show
    /// it, has none) still offers the button: blocking would leave the
    /// account undeletable there for good (App Review 5.1.1(v)), and a
    /// duplicate request only restarts the 30-day clock.
    @Test(arguments: [Code.unimplemented, .permissionDenied, .notFound])
    func aRefusedReadStillOffersTheButton(code: Code) async {
        let model = DeleteAccountViewModel(lifecycle: StubLifecycle(readError: .refused(code)), now: { Self.today })
        await model.load()
        #expect(model.phase == .ready(permanentOn: AccountDeletionPolicy.permanentDate(requestedAt: Self.today)))
    }

    /// The repository keeps a refusal's code and folds a call that got no
    /// answer into a transport failure; a step-up refusal stays a step-up.
    @Test func theRepositoryTellsARefusalFromNoAnswer() {
        for code in [Code.unimplemented, .permissionDenied, .notFound] {
            #expect(AccountRepository.gdprError(ConnectError(code: code, message: "no")) == .refused(code))
        }
        for code in [Code.unavailable, .deadlineExceeded, .canceled, .unknown] {
            guard case .transport = AccountRepository.gdprError(ConnectError(code: code, message: "down")) else {
                Issue.record("\(code) should be a transport failure")
                continue
            }
        }
        #expect(AccountRepository.gdprError(ConnectError(code: .permissionDenied, message: "step_up_required")) == .stepUpRequired)
    }

    /// A step-up refusal on the read is not a refusal of the record: the
    /// state is unknown, so it fails with a retry.
    @Test func aStepUpOnTheReadIsAFailure() async {
        let model = DeleteAccountViewModel(lifecycle: StubLifecycle(readError: .stepUpRequired), now: { Self.today })
        await model.load()
        #expect(model.phase == .failed)
    }

    @Test func theChecklistNamesWhatWillBeLost() async {
        let checklist = DeletionChecklist(profileHandles: ["you", "you.work"], likes: 1_250, gems: 3)
        let model = DeleteAccountViewModel(lifecycle: StubLifecycle(), checklist: { checklist }, now: { Self.today })
        await model.load()
        #expect(model.checklist == checklist)
        let lines = DeleteAccountViewController.consequences(for: checklist, namesWallet: true)
        #expect(lines.first == "All 2 profiles on this account: @you, @you.work")
        #expect(lines.last?.hasPrefix("Your \(1_250.formatted()) likes and 3 crowns.") == true, "grouped as the locale does")
        #expect(lines.last?.contains("can't be refunded") == true)

        #expect(DeleteAccountViewController.consequences(for: nil, namesWallet: true)
            == ["Every profile on this account", "Posts, comments and messages",
                "Followers, following and saved posts", "Likes and crowns in your wallet"])
        // The economy paused (#3096): no wallet to lose, so none is named.
        #expect(DeleteAccountViewController.consequences(for: checklist, namesWallet: false).count == 3)
        #expect(DeleteAccountViewController.consequences(for: checklist, namesWallet: false)
            .allSatisfy { !$0.contains("wallet") && !$0.contains("crown") })
    }

    /// The sections are the same before and after the account is read, so
    /// nothing is inserted above the button when the read lands; bones stand
    /// in for the consequence lines one for one.
    @Test func theLayoutDoesNotMoveWhenTheReadLands() {
        let permanent = AccountDeletionPolicy.permanentDate(requestedAt: Self.today)
        let loading = DeleteAccountViewController.layout(phase: .loading, checklist: nil, offersDataExport: true, canCancel: true)
        let ready = DeleteAccountViewController.layout(
            phase: .ready(permanentOn: permanent), checklist: DeletionChecklist(profileHandles: ["you"]),
            offersDataExport: true, canCancel: true
        )
        #expect(loading.map(\.0) == [.consequences, .beforeYouGo, .action])
        #expect(ready.map(\.0) == loading.map(\.0))
        #expect(loading[0].1.count == ready[0].1.count)
        #expect(loading[0].1.allSatisfy { if case .skeleton = $0 { true } else { false } })
        #expect(ready[2].1 == [.delete])
    }

    /// The checklist and the phase arrive in one change: the screen redraws
    /// once, with the named consequences, not once with the general wording
    /// and again with the names.
    @Test func theChecklistAndThePhaseArriveTogether() async {
        let checklist = DeletionChecklist(profileHandles: ["you"], likes: 10, gems: nil)
        let model = DeleteAccountViewModel(lifecycle: StubLifecycle(), checklist: { checklist }, now: { Self.today })
        var changes: [(DeleteAccountViewModel.Phase, DeletionChecklist?)] = []
        model.onChange = { changes.append((model.phase, model.checklist)) }
        await model.load()
        #expect(changes.count == 1)
        #expect(changes.first?.1 == checklist)
        #expect(changes.first?.0 == .ready(permanentOn: AccountDeletionPolicy.permanentDate(requestedAt: Self.today)))
    }

    @Test func theChecklistWordsEachCase() {
        #expect(DeleteAccountViewController.profilesLine(["you"]) == "Your profile @you")
        #expect(DeleteAccountViewController.profilesLine([]) == "Every profile on this account")
        #expect(DeleteAccountViewController.profilesLine(["a1", "b2", "c3", "d4", "e5"])
            == "All 5 profiles on this account: @a1, @b2, @c3 and 2 more")
        #expect(DeleteAccountViewController.walletLine(likes: 0, gems: 1) == "Your 1 crown. They can't be refunded or moved to another account")
        #expect(DeleteAccountViewController.walletLine(likes: 0, gems: 0) == "Likes and crowns in your wallet")
        #expect(DeleteAccountViewController.walletLine(likes: nil, gems: nil) == "Likes and crowns in your wallet")
    }

    @Test func requestingSendsOnceAndReturnsThePermanentDate() async throws {
        let stub = StubLifecycle()
        let model = DeleteAccountViewModel(lifecycle: stub, now: { Self.today })
        await model.load()
        let permanent = try await model.requestDeletion()
        #expect(await stub.requests == 1)
        #expect(permanent == AccountDeletionPolicy.permanentDate(requestedAt: Self.today))
        #expect(model.phase == .requested(on: Self.today, permanentOn: permanent))
    }

    @Test func theFooterGivesTheDateAndTheWayBack() {
        let permanent = AccountDeletionPolicy.permanentDate(requestedAt: Self.today)
        let ready = DeleteAccountViewController.footer(for: .ready(permanentOn: permanent)) ?? ""
        #expect(ready.contains("30 days"))
        #expect(ready.contains("logging back in cancels it"))
        let requested = DeleteAccountViewController.footer(for: .requested(on: Self.today, permanentOn: permanent)) ?? ""
        #expect(requested.contains("You asked to delete this account"))
        #expect(DeleteAccountViewController.footer(for: .loading) == nil)
    }
}

private actor StubLifecycle: AccountLifecycleManaging {
    private let requestedAt: Date?
    private var readError: AccountError?
    private(set) var requests = 0

    init(requestedAt: Date? = nil, readError: AccountError? = nil) {
        self.requestedAt = requestedAt
        self.readError = readError
    }

    func setReadError(_ error: AccountError?) { readError = error }

    func requestDeletion() async throws { requests += 1 }

    func requestDataExport() async throws {}

    func gdprStatus() async throws -> AccountGdprStatus {
        if let readError { throw readError }
        return AccountGdprStatus(deletionRequestedAt: requestedAt)
    }
}
