import Testing
import UIKit
@testable import ShareSheet

/// A chip whose action takes a while (#3111): its ring says how far it is, it
/// becomes the way to stop it, and its caption never moves the tray.
@MainActor
struct ShareActionProgressTests {
    @Test func aRunningChipShowsItsRingAndStopsWhenTouched() {
        let progress = ShareActionProgress()
        var taps = 0
        let chip = ShareActionChip(title: "Save to Photos", symbol: "core.download", prominent: false, progress: progress) {
            taps += 1
        }
        #expect(chip.debugRingFraction == nil)
        #expect(chip.debugSpokenLabel == "Save to Photos")

        progress.state = .running(0.4)
        #expect(chip.debugRingFraction == 0.4)
        #expect(chip.debugSpokenLabel == "Cancel, Save to Photos")
        #expect(chip.debugCaption == "Save to Photos", "the tray's height is the sheet's")

        progress.state = .done
        #expect(chip.debugRingFraction == nil)
        #expect(chip.debugSpokenLabel == "Saved, Save to Photos")

        chip.debugTap()
        #expect(taps == 1, "the sheet decides what a touch does")
    }

    /// Reopened on a save still running, the chip starts where it is.
    @Test func aChipMadeOnARunningActionShowsIt() {
        let progress = ShareActionProgress()
        progress.state = .running(0.7)
        let chip = ShareActionChip(title: "Save all (5)", symbol: "core.download", prominent: false, progress: progress) {}
        #expect(chip.debugRingFraction == 0.7)
    }
}
