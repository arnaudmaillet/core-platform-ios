import Testing
import UIKit
@testable import Upload

/// The extra time iOS gives an app that has left (#3107): given back when it
/// is over, or kept past it the app is killed.
@MainActor
struct BackgroundTimeTests {
    private final class Phone {
        var begun = 0
        var ended: [UIBackgroundTaskIdentifier] = []
        var runOut: (@MainActor @Sendable () -> Void)?
        var refuses = false
    }

    private let phone = Phone()

    private func time() -> BackgroundTime {
        BackgroundTime(
            begin: { [phone] over in
                guard !phone.refuses else { return nil }
                phone.begun += 1
                phone.runOut = over
                return UIBackgroundTaskIdentifier(rawValue: phone.begun)
            },
            end: { [phone] in phone.ended.append($0) }
        )
    }

    /// Over in the middle of the work, it is given back on the spot, once, and
    /// asked for again at the wake.
    @Test func timeThatRunsOutIsGivenBackAndAskedForAgain() {
        let time = time()
        time.isNeeded = true
        time.ask()
        time.ask()
        #expect(phone.begun == 1 && time.isHeld)

        phone.runOut?()
        #expect(phone.ended.map(\.rawValue) == [1] && !time.isHeld)

        time.ask()
        #expect(phone.begun == 2 && time.isHeld)
        time.isNeeded = false
        #expect(phone.ended.map(\.rawValue) == [1, 2])
        phone.runOut?()
        #expect(phone.ended.count == 2, "given back twice")
    }

    @Test func nothingIsAskedForNothing() {
        let time = time()
        #expect(!time.ask())
        time.isNeeded = true
        phone.refuses = true
        #expect(time.ask() && !time.isHeld)
        time.isNeeded = false
        #expect(phone.begun == 0 && phone.ended.isEmpty)
    }
}
