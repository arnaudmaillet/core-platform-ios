import DesignSystem
import Testing
import UIKit
@testable import Search

/// "Clear all", in the Recent header, sits in the shared glass bubble the
/// Recent capsule wears once it pins (owner on PR #2865, 2026-12-12), and
/// keeps its title, its label and its action.
@MainActor
struct SearchClearAllGlassTests {
    private func makeRecentHeader() -> ExploreSectionHeaderView {
        let header = ExploreSectionHeaderView(frame: CGRect(x: 0, y: 0, width: 440, height: 60))
        header.configure(title: SearchSection.recent.title, actionTitle: SearchSection.recent.actionTitle)
        header.layoutIfNeeded()
        return header
    }

    @Test func clearAllIsTheSharedGlassActionAndFollowsRecentsCapsule() {
        let header = makeRecentHeader()
        let action = header.debugActionButton
        #expect(!action.isHidden)
        #expect(action.actionTitle == "Clear all")
        #expect(action.accessibilityLabel == "Clear all")
        #expect(action.presentation == .inline)

        let inline = header.debugPill.configuration?.background
        header.debugPill.setPresentation(.pinned, animated: false)
        #expect(action.presentation == .pinned)
        // The Recent capsule's own glass, not a lookalike.
        #expect(action.configuration?.background == header.debugPill.configuration?.background)
        #expect(action.configuration?.background != inline)
        #expect(action.configuration?.cornerStyle == .capsule)
    }

    @Test func clearAllStillFiresTheHeadersActionInBothShapes() {
        let header = makeRecentHeader()
        var cleared = 0
        header.onAction = { cleared += 1 }
        header.debugActionButton.sendActions(for: .primaryActionTriggered)
        header.debugPill.setPresentation(.pinned, animated: false)
        header.debugActionButton.sendActions(for: .primaryActionTriggered)
        #expect(cleared == 2)
    }

    @Test func suggestionsHaveNoAction() {
        let header = ExploreSectionHeaderView(frame: CGRect(x: 0, y: 0, width: 440, height: 60))
        header.configure(title: SearchSection.suggestions.title, actionTitle: SearchSection.suggestions.actionTitle)
        #expect(header.debugActionButton.isHidden)
    }
}
