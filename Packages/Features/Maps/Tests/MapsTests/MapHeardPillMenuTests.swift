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

    /// The owner (#2948, 2026-12-15): under the annotation the menu opens
    /// downward, above it upward — away from the face. A pill above its face
    /// attaches its menu at UIKit's own upward point, above the pill.
    @Test func itsMenuOpensAwayFromTheFace() {
        let pill = MapHeardPillView(frame: CGRect(x: 0, y: 0, width: 180, height: MapHeardPillView.height))
        pill.layoutIfNeeded()
        pill.surface.opensUpward = true
        let up = pill.surface.menuAttachmentPoint(for: UIContextMenuConfiguration())
        #expect(up.y < pill.surface.bounds.minY, "above the pill: upward")
        pill.surface.opensUpward = false
        let down = pill.surface.menuAttachmentPoint(for: UIContextMenuConfiguration())
        #expect(down.y == pill.surface.bounds.maxY)
        let bounds = CGRect(x: 0, y: 0, width: 180, height: 32)
        typealias Surface = MapHeardPillView.MenuSurface
        #expect(Surface.attachment(opensUpward: true, system: 22.5, bounds: bounds) == -22.5, "UIKit's upward point")
        #expect(Surface.attachment(opensUpward: true, system: -22.5, bounds: bounds) == -22.5)
        #expect(Surface.attachment(opensUpward: true, system: 0, bounds: bounds) == -32)
        #expect(Surface.attachment(opensUpward: false, system: -22.5, bounds: bounds) == 32)
    }

    /// The side is the pill's place against its face: above it (the common
    /// case since #2982 r23), or under it where the top bar would cover it.
    @Test func theSideFollowsWhereThePillStands() {
        let face = CGRect(x: 100, y: 300, width: 134, height: 168)
        let bounds = CGRect(x: 0, y: 0, width: 402, height: 874)
        let roomy = MapsViewController.pillFrame(
            face: face, size: CGSize(width: 134, height: 32), bounds: bounds, insets: .zero
        )
        #expect(roomy.maxY <= face.minY, "above the face")
        #expect(MapHeardMenuLift.side(pill: roomy, face: face) == .above)
        let underTheBar = UIEdgeInsets(top: 280, left: 16, bottom: 0, right: 16)
        let high = MapsViewController.pillFrame(
            face: face, size: CGSize(width: 134, height: 32), bounds: bounds, insets: underTheBar
        )
        #expect(high.minY >= face.maxY, "under the face near the top bar")
        #expect(MapHeardMenuLift.side(pill: high, face: face) == .below)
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
