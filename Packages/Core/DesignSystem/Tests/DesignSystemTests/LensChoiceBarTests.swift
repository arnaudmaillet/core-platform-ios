import Testing
import UIKit
@testable import DesignSystem

/// The choices of a held control, under the tabs' own lens (#3216).
@MainActor
@Suite(.serialized)
struct LensChoiceBarTests {
    private let cells = (0..<2).map { CGRect(x: 4 + 72 * CGFloat($0), y: 4, width: 72, height: 40) }

    private func bar(_ chosen: Int = 0) -> LensChoiceBar {
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 24)).image { _ in }
        let bar = LensChoiceBar([picture, picture], cells: cells, chosen: chosen)
        bar.frame = CGRect(x: 100, y: 100, width: 152, height: 48)
        bar.layoutIfNeeded()
        return bar
    }

    /// The lens is on the choice it comes up with, and takes no touch.
    @Test(arguments: [0, 1]) func itComesUpOnItsChoice(_ chosen: Int) {
        let bar = bar(chosen)
        #expect(bar.choice == chosen && abs(bar.debugLens.frame.midX - cells[chosen].midX) < 0.5)
        #expect(!bar.isUserInteractionEnabled && bar.debugPictures.allSatisfy { $0.renderingMode == .alwaysOriginal })
    }

    /// It springs to the choice under the finger, leaning a little towards it and
    /// never off its picture; none chosen, then one again.
    @Test func theLensGoesToTheChoice() {
        let bar = bar()
        for (choice, finger) in [(0, CGFloat(70)), (1, 80), (1, 400), (0, -50)] {
            bar.choose(choice, pulledTo: finger)
            bar.debugSettleLens()
            #expect(bar.debugPictureAlphas == (choice == 0 ? [1, 0.5] : [0.5, 1]))
            #expect(bar.choice == choice && abs(bar.debugLens.frame.midX - cells[choice].midX) < 4.1, "\(finger)")
        }
        bar.choose(nil, pulledTo: 400)
        #expect(bar.choice == nil)
        bar.choose(1, pulledTo: 110)
        bar.debugSettleLens()
        #expect(bar.choice == 1 && abs(bar.debugLens.frame.midX - cells[1].midX) < 4.1)
    }
}
