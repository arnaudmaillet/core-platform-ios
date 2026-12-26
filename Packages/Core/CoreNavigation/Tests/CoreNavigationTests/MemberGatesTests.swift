import CoreModels
import Testing
import UIKit
@testable import CoreNavigation

@MainActor
private final class FakeSignUpPresenter: SignUpPresenting {
    private(set) var presented: [GatedAction?] = []
    private var completion: (@MainActor (Bool) -> Void)?

    func presentSignUp(for action: GatedAction?, completion: @escaping @MainActor (Bool) -> Void) {
        presented.append(action)
        self.completion = completion
    }

    func finish(signedIn: Bool) {
        completion?(signedIn)
        completion = nil
    }
}

/// A controller that holds the gate, as the shell's tab bar controller does.
private final class GateHolder: UIViewController, MemberGateProviding {
    let memberGate: any MemberGating
    init(gate: any MemberGating) {
        memberGate = gate
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }
}

@MainActor
struct MemberGatesTests {
    /// A control inside the holder's view, so the lookup climbs the chain.
    private func control(in holder: GateHolder) -> UIButton {
        let button = UIButton()
        holder.view.addSubview(button)
        return button
    }

    /// A guest is a gate that says "not a member"; a member, or no gate up
    /// the chain (tests, previews), is not (#1146).
    @Test func isGuestReadsTheGateUpTheChain() {
        // Held here: a view does not keep its superview's controller alive.
        let guest = GateHolder(gate: MemberGate(isMember: false))
        let member = GateHolder(gate: MemberGate(isMember: true))
        #expect(MemberGates.isGuest(control(in: guest)))
        #expect(!MemberGates.isGuest(control(in: member)))
        #expect(!MemberGates.isGuest(UIButton()))
    }

    @Test func aMemberRunsTheActionInTheSameTurn() {
        let holder = GateHolder(gate: MemberGate(isMember: true))
        var ran = false

        MemberGates.perform(.like, from: control(in: holder)) { ran = true }

        #expect(ran)
    }

    @Test func withNoGateUpTheChainTheActionRuns() {
        var ran = false

        MemberGates.perform(.like, from: UIButton()) { ran = true }

        #expect(ran)
    }

    @Test func aGuestRunsTheActionOnlyAfterSigningUp() async {
        let presenter = FakeSignUpPresenter()
        let gate = MemberGate()
        gate.presenter = presenter
        let holder = GateHolder(gate: gate)
        var ran = false

        MemberGates.perform(.save, from: control(in: holder)) { ran = true }
        #expect(!ran)
        while presenter.presented.isEmpty { await Task.yield() }
        presenter.finish(signedIn: true)
        for _ in 0..<10 where !ran { await Task.yield() }

        #expect(ran)
        #expect(presenter.presented == [.save])
    }

    @Test func aGuestWhoClosesTheSheetNeverRunsTheAction() async {
        let presenter = FakeSignUpPresenter()
        let gate = MemberGate()
        gate.presenter = presenter
        let holder = GateHolder(gate: gate)
        var ran = false

        MemberGates.perform(.create, from: control(in: holder)) { ran = true }
        while presenter.presented.isEmpty { await Task.yield() }
        presenter.finish(signedIn: false)
        for _ in 0..<10 { await Task.yield() }

        #expect(!ran)
    }

    /// A member's tap flips a toggle, on or off, in the same turn.
    @Test(arguments: [false, true])
    func aMembersTapFlipsAToggle(on: Bool) {
        let holder = GateHolder(gate: MemberGate(isMember: true))
        var isOn = on, drawn = 0

        MemberGates.toggle(.like, from: control(in: holder), isOn: { isOn }, flip: { isOn.toggle() }, then: { drawn += 1 })

        #expect(isOn == !on)
        #expect(drawn == 1)
    }

    /// A guest's tap meant on: signed in to an account that already has it,
    /// it takes nothing back, and the control is drawn again either way.
    @Test(arguments: [false, true])
    func aGuestsTapNeverTurnsAToggleOff(accountHasIt: Bool) async {
        let presenter = FakeSignUpPresenter()
        let gate = MemberGate()
        gate.presenter = presenter
        let holder = GateHolder(gate: gate)
        var isOn = false, drawn = 0

        MemberGates.toggle(.save, from: control(in: holder), isOn: { isOn }, flip: { isOn.toggle() }, then: { drawn += 1 })
        while presenter.presented.isEmpty { await Task.yield() }
        isOn = accountHasIt
        presenter.finish(signedIn: true)
        for _ in 0..<10 where drawn == 0 { await Task.yield() }

        #expect(isOn)
        #expect(drawn == 1)
    }
}
