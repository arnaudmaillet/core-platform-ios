import DesignSystem
import Testing
import UIKit
@testable import CoreNavigation

/// The "+" in the map's top bar (#2489, #3139): at the screen's edge, a menu
/// whose rows open their destination, and a guest's Sign in in its place —
/// the same item, re-dressed in place.
@MainActor
struct CreateBarItemTests {
    private final class Spy {
        var opened: [CreateDestination] = []
        var signIns = 0
    }

    private func make(channels: Bool = false) -> (CreateBarItem, Spy) {
        let spy = Spy()
        let item = CreateBarItem(
            destinations: CreateDestination.offered(channels: channels),
            open: { spy.opened.append($0) },
            signIn: { spy.signIns += 1 }
        )
        return (item, spy)
    }

    /// Runs `action` as a tap would: through a control's primary action.
    private func fire(_ action: UIAction) {
        let control = UIButton(type: .system)
        control.addAction(action, for: .primaryActionTriggered)
        control.sendActions(for: .primaryActionTriggered)
    }

    private func makeSearch() -> UIBarButtonItem {
        let item = UIBarButtonItem(image: UIImage(), primaryAction: UIAction { _ in })
        item.identifier = "foryou.search"
        return item
    }

    @Test func theMenuOffersThePostWaysWithoutTheChannels() {
        #expect(CreateDestination.offered(channels: false) == [.camera, .upload, .text])
        #expect(CreateDestination.offered(channels: true) == [.camera, .upload, .text, .channel])
    }

    /// A member: the "+" with its menu, one row per destination, in order.
    @Test func aMembersItemIsThePlusWithItsMenu() {
        let (create, _) = make()
        create.showSignIn(false)
        #expect(create.item.identifier == CreateBarItem.identifier)
        #expect(create.item.accessibilityLabel == "Create")
        #expect(create.item.primaryAction == nil)
        #expect(create.item.style == .prominent, "the screen's one primary action (#3139)")
        #expect(create.item.tintColor == Palette.prominentGlassTint)
        let titles = create.item.menu?.children.map(\.title)
        #expect(titles == ["Camera", "Upload Media", "Text Post"])
    }

    @Test func eachRowOpensItsOwnDestination() {
        let (create, spy) = make(channels: true)
        let rows = create.item.menu?.children.compactMap { $0 as? UIAction } ?? []
        #expect(rows.count == 4)
        rows.forEach(fire)
        #expect(spy.opened == [.camera, .upload, .text, .channel])
        #expect(spy.signIns == 0)
    }

    @Test func newChannelIsOfferedOnlyWithTheChannels() {
        let (withoutChannels, _) = make(channels: false)
        let (withChannels, _) = make(channels: true)
        #expect(withoutChannels.item.menu?.children.contains { $0.title == "New Channel" } == false)
        #expect(withChannels.item.menu?.children.last?.title == "New Channel")
    }

    /// A post left unfinished is offered back above the destinations (#3106),
    /// under a title that asks, and the offer goes when the post does.
    @Test func anUnfinishedPostIsOfferedAtTheTopOfTheMenu() throws {
        let (create, spy) = make()
        var answers: [String] = []
        create.offer(.init(
            detail: "3 items", resume: { answers.append("resume") },
            keep: { answers.append("keep") }, discard: { answers.append("discard") }
        ))

        let sections = try #require(create.item.menu?.children as? [UIMenu])
        #expect(sections.first?.title == "Continue your post?")
        let offered = sections.first?.children.compactMap { $0 as? UIAction } ?? []
        #expect(offered.map(\.title) == ["Continue", "Save to Drafts", "Discard"])
        #expect(offered.first?.subtitle == "3 items")
        #expect(offered.last?.attributes == .destructive)
        #expect(sections.last?.children.map(\.title) == ["Camera", "Upload Media", "Text Post"])
        offered.forEach(fire)
        #expect(answers == ["resume", "keep", "discard"])
        #expect(spy.opened.isEmpty)

        create.offer(nil)
        #expect(create.item.menu?.children.map(\.title) == ["Camera", "Upload Media", "Text Post"])
    }

    /// Another screen offers the same "+" (#3115): its rows, its
    /// destinations, and the post left unfinished as it comes and goes.
    @Test func anotherScreenOffersTheSameWayIn() throws {
        let (create, spy) = make()
        let entry: any CreateEntry = create
        #expect(entry.createRows.map(\.title) == ["Camera", "Upload Media", "Text Post"])
        entry.open(.upload)
        #expect(spy.opened == [.upload])
        #expect(entry.continueUnfinished == nil)

        var resumed = 0
        var changes = 0
        var observation: AnyObject? = entry.observeUnfinished { changes += 1 }
        // The pool the app drains at each turn of its run loop: it holds the
        // observers a call went through.
        autoreleasepool {
            create.offer(.init(detail: "1 photo", resume: { resumed += 1 }, keep: {}, discard: {}))
        }
        #expect(changes == 1)
        let resume = try #require(entry.continueUnfinished)
        resume()
        #expect(resumed == 1)
        #expect(entry.createRows.first?.title == "Continue your post?")

        withExtendedLifetime(observation) {}
        observation = nil
        create.offer(nil)
        #expect(changes == 1, "still called after the observation was let go")
        #expect(entry.continueUnfinished == nil)
    }

    /// The offer waits behind a guest's Sign in, and comes with the member.
    @Test func aGuestIsOfferedNothing() {
        let (create, _) = make()
        create.showSignIn(true)
        create.offer(.init(detail: "1 video", resume: {}, keep: {}, discard: {}))
        #expect(create.item.menu == nil)
        create.showSignIn(false)
        #expect(create.item.menu?.children.first?.title == "Continue your post?")
    }

    /// `[0]` is the screen edge: the "+" there, search just inboard (#3139).
    @Test func theItemHoldsTheEdgeAndSearchStandsInboard() {
        let (create, _) = make()
        let search = makeSearch()
        let group = create.trailingGroup(search: search)
        #expect(group.count == 2)
        #expect(group.first === create.item)
        #expect(group.last === search)
    }

    /// Two bubbles, never one shared platter (#3093): a member's "+" and a
    /// guest's Sign in alike, and still two after signing in or out, which
    /// re-dresses the item already in the bar.
    @Test func theItemAndSearchEachStandInTheirOwnBubble() {
        let (create, _) = make()
        let group = create.trailingGroup(search: makeSearch())
        for guest in [false, true, false] {
            create.showSignIn(guest)
            #expect(group.allSatisfy { !$0.sharesBackground }, "guest: \(guest)")
        }
        let (door, _) = make()
        door.showSignIn(true)
        #expect(door.trailingGroup(search: makeSearch()).allSatisfy { !$0.sharesBackground })
    }

    /// A guest: Sign in in the "+"'s place, prominent, one tap to the sheet
    /// — no menu of things they cannot do yet.
    @Test func aGuestsItemIsSignIn() throws {
        let (create, spy) = make()
        create.showSignIn(true)
        #expect(create.isSignIn)
        #expect(create.item.accessibilityLabel == "Sign in")
        #expect(create.item.style == .prominent)
        #expect(create.item.menu == nil)
        #expect(create.item.image != nil)
        // The door in OUTLINE (the owner, 2026-12-18, #3013), against the
        // primary role's fill — this button only: the role still fills.
        #expect(CreateBarItem.signInSymbol == .login && CreateBarItem.signInSymbol.rawValue == "core.login")
        #expect(AppSymbol.login.shape(role: .primary) == .loginFill, "the role table moved: only this site takes the outline")
        fire(try #require(create.item.primaryAction))
        #expect(spy.signIns == 1)
        #expect(spy.opened.isEmpty)
    }

    /// Signing in and out re-dresses the SAME instance (R3): the trailing
    /// group's list does not change, so the bar redraws this item alone.
    @Test func signingInAndOutKeepsTheInstance() {
        let (create, _) = make()
        let item = create.item
        create.showSignIn(true)
        #expect(create.item === item)
        #expect(create.item.style == .prominent && create.item.tintColor == Palette.prominentGlassTint)
        create.showSignIn(false)
        #expect(create.item === item)
        #expect(create.item.menu?.children.count == 3)
        #expect(create.item.primaryAction == nil)
        #expect(create.item.style == .prominent && create.item.tintColor == Palette.prominentGlassTint)
        #expect(create.item.accessibilityLabel == "Create")
        #expect(create.item.image != nil)
    }

    /// The pink that covers what a menu closed early leaves in tinted glass:
    /// in the light appearance only, where the glass is as opaque as it.
    @Test func thePlusCarriesItsPinkInLightOnly() throws {
        let light = try picture(.light), dark = try picture(.dark)
        for image in [CreateBarPicture.image, light, dark] {
            #expect(image.size == CGSize(width: 44, height: 44), "the bubble would grow with it: \(image.size)")
        }
        #expect(light.renderingMode == .alwaysOriginal && dark.renderingMode == .alwaysOriginal)
        #expect(light.size == dark.size && light.alignmentRectInsets == dark.alignmentRectInsets, "the plus must not move")
        // Beside the plus, inside the leftover; then the bubble's own edge.
        #expect(try alpha(of: light, x: 0.32, y: 0.32) > 0.99)
        #expect(try alpha(of: dark, x: 0.32, y: 0.32) == 0)
        #expect(try alpha(of: light, x: 0.5, y: 0.01) < 0.2, "an edge would show on the glass")
        // The plus itself, in both.
        #expect(try alpha(of: light, x: 0.5, y: 0.5) > 0.9)
        #expect(try alpha(of: dark, x: 0.5, y: 0.5) > 0.9)
    }

    /// As a view in a window of that appearance gets it.
    private func picture(_ style: UIUserInterfaceStyle) throws -> UIImage {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.overrideUserInterfaceStyle = style
        window.updateTraitsIfNeeded()
        return try #require(CreateBarPicture.image.imageAsset?.image(with: window.traitCollection))
    }

    private func alpha(of image: UIImage, x: CGFloat, y: CGFloat) throws -> CGFloat {
        let picture = try #require(image.cgImage)
        var pixel: [UInt8] = [0, 0, 0, 0]
        let context = try #require(CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let width = CGFloat(picture.width), height = CGFloat(picture.height)
        context.draw(picture, in: CGRect(x: -x * width, y: -(1 - y) * height, width: width, height: height))
        return CGFloat(pixel[3]) / 255
    }
}
