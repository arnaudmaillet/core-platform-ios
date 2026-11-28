import DesignSystem
import Testing
import UIKit
@testable import MediaCore
@testable import MediaUI

/// What a tap on a person beside content does (#2145, #2594): it opens the
/// profile; there is no hold, no haptic and no custom action; nothing at all
/// without a person.
@MainActor
struct PersonOpeningTests {
    private final class Opened {
        var count = 0
    }

    private func opening(person: @escaping () -> Bool = { true }) -> (PersonOpening, Opened, UIView) {
        let view = UIView()
        let opened = Opened()
        let opening = PersonOpening(on: view)
        opening.hasPerson = person
        opening.open = { opened.count += 1 }
        return (opening, opened, view)
    }

    @Test func aTapOpensTheProfileWithNoHaptic() {
        let (opening, opened, _) = opening()
        let played = HapticRecorder.recording { opening.debugTap() }
        #expect(opened.count == 1)
        #expect(played.isEmpty, "a tap on a person played a haptic")
    }

    /// A group, or an id not known yet: no action.
    @Test func noPersonNoAction() {
        var known = false
        let (opening, opened, _) = opening(person: { known })
        opening.debugTap()
        #expect(opened.count == 0)
        // The id lands: it works at once.
        known = true
        opening.debugTap()
        #expect(opened.count == 1)
    }

    /// One tap recogniser, no long press, and no custom action for
    /// VoiceOver: its activation is the tap (#2594).
    @Test func thePersonTakesATapOnly() {
        let (opening, _, view) = opening()
        let recognizers = view.gestureRecognizers ?? []
        #expect(recognizers.count == 1)
        #expect(recognizers.first is UITapGestureRecognizer)
        #expect(!recognizers.contains { $0 is UILongPressGestureRecognizer }, "a person still takes a hold")
        #expect(view.accessibilityCustomActions?.isEmpty ?? true, "a custom action stands beside the tap")
        withExtendedLifetime(opening) {}
    }
}
