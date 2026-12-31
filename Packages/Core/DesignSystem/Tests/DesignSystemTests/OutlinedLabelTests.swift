import Testing
import UIKit
@testable import DesignSystem

@MainActor
struct OutlinedLabelTests {
    /// A bar asks its title view for `sizeThatFits` (#3240): without the ink's
    /// margin, "Marseille" lost its last letters to "…".
    @Test func bothSizesHoldTheInk() {
        let label = OutlinedLabel()
        label.font = .systemFont(ofSize: 17, weight: .semibold)
        label.text = "Marseille"
        let room = CGSize(width: 1_000, height: 1_000)
        let fitting = label.sizeThatFits(room), intrinsic = label.intrinsicContentSize
        #expect(abs(fitting.width - intrinsic.width) < 1 && abs(fitting.height - intrinsic.height) < 1)
        let plain = UILabel()
        plain.font = label.font
        plain.text = label.text
        #expect(fitting.width >= plain.sizeThatFits(room).width + OutlinedText.inkMargin * 2 - 1)
    }
}
