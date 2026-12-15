import Testing
import UIKit
@testable import Maps

// The heard pill (#2925) is the face menu's source (#2928, the owner's
// device check 2026-12-15): a system glass button whose own image and title
// carry the avatar and the words, so the menu morphs the whole pill.

@MainActor
struct MapHeardPillMenuTests {
    private let content = MapHeardPillView.Content(name: "Léa", avatarURL: nil, age: "2h", reason: .new)

    /// The avatar and the words are the button's configuration, never views
    /// laid over it: the menu's morph carries them out and back.
    @Test func theAvatarAndTheWordsAreTheGlassButtonsOwnContent() throws {
        let pill = MapHeardPillView(frame: CGRect(x: 0, y: 0, width: 200, height: MapHeardPillView.height))
        pill.show(content, pipeline: nil)
        #expect(pill.subviews == [pill.surface])
        let configuration = try #require(pill.surface.configuration)
        #expect(configuration.image != nil)
        let title = String(try #require(configuration.attributedTitle).characters)
        #expect(title == "Léa · 2h · New")
    }

    /// Without a menu, asking to open it changes nothing: a tap stays the
    /// pill's (profile or post).
    @Test func openingWithoutAMenuLeavesTheTapToThePill() {
        let pill = MapHeardPillView(frame: .zero)
        pill.openMenu()
        #expect(!pill.surface.showsMenuAsPrimaryAction)
    }

    /// The face's menu is the glass button's own, so the system morphs it
    /// out of the whole pill (the press itself needs a window: device check).
    @Test func theFacesMenuIsTheGlassButtonsOwn() {
        let pill = MapHeardPillView(frame: .zero)
        pill.menu = UIMenu(children: [UIAction(title: "Hide this post") { _ in }])
        #expect(pill.surface.menu?.children.map(\.title) == ["Hide this post"])
        #expect(!pill.surface.showsMenuAsPrimaryAction)
    }

    /// Its width follows its words, within the limit given.
    @Test func itsWidthFollowsItsWordsWithinTheLimit() {
        let short = MapHeardPillView(frame: .zero)
        short.show(content, pipeline: nil)
        let long = MapHeardPillView(frame: .zero)
        long.show(
            .init(name: "Maximilienne-Alexandra", avatarURL: nil, age: "3d", reason: .topNearby), pipeline: nil
        )
        #expect(short.fittingWidth(limit: 400) < long.fittingWidth(limit: 400))
        #expect(long.fittingWidth(limit: 120) <= 120)
    }

    /// ⚠️ UIKit opens a button's menu by the button's half of the screen
    /// (#2948: from a pill below the middle it grew upward over the heard
    /// post). Attached at the pill's bottom edge, it opens downward wherever
    /// the pill stands.
    @Test func itsMenuIsAttachedUnderThePillSoItOpensDownward() {
        let pill = MapHeardPillView(frame: CGRect(x: 0, y: 0, width: 180, height: MapHeardPillView.height))
        pill.layoutIfNeeded()
        let point = pill.surface.menuAttachmentPoint(for: UIContextMenuConfiguration())
        #expect(point.y == pill.surface.bounds.maxY)
    }

    /// A long press on the pill too low for its menu: the screen takes it
    /// over (the map rises first), so none opens from this press.
    @Test func aLongPressTheScreenTakesOverOpensNoMenuNow() {
        let pill = MapHeardPillView(frame: CGRect(x: 0, y: 0, width: 180, height: MapHeardPillView.height))
        pill.menu = UIMenu(children: [UIAction(title: "Hide this post") { _ in }])
        let interaction = UIContextMenuInteraction(delegate: pill.surface)
        var asked = 0
        pill.surface.defersMenu = {
            asked += 1
            return true
        }
        #expect(pill.surface.contextMenuInteraction(interaction, configurationForMenuAtLocation: .zero) == nil)
        #expect(asked == 1)
    }
}
