import CoreModels
import CoreNavigation
import CoreStorage
import DesignSystem
import FeedInterface
import MediaCore
import MediaCoreFixtures
import PostGrid
import Testing
import TestSupport
import UIKit
@testable import Feed

/// The sound sheet's toolbar when the sound can't be reused (#3164): save and
/// share with their words, half the bar each, whatever its width, the text
/// size or the state — on the sheet and on a section pushed from it.
@MainActor
struct SoundSheetToolbarTests {
    private func sheet(tiles count: Int = 1, reusable: Bool = false) -> SoundSheetViewController {
        let ids = (0..<count).map { PostID("p\($0)") }
        let dealt = SoundSheetSections.make(
            rankings: PostSoundRankings(popular: ids, recent: ids.reversed()), current: PostID("watched"),
            original: nil, isMedia: { _ in true }
        )
        let suite = "SoundSheetToolbarTests.\(UUID().uuidString)"
        let controller = SoundSheetViewController(
            sound: PostSound(
                id: "clip-01", title: nil, artist: "@ava", previewURL: nil, artworkURL: nil, duration: 6
            ),
            authorHandle: "ava",
            fallbackArtworkURL: nil,
            sections: dealt.sections,
            tiles: ids.map { .init(postID: $0, thumbnailURL: nil, caption: nil, isOriginal: false, isLoaded: true) },
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            savedSounds: SavedSoundStore(defaults: UserDefaults(suiteName: suite) ?? .standard, scope: StorageScope()),
            bookmarks: PostBookmarkStore(scope: StorageScope())
        )
        if reusable { controller.onUseSound = { _, _ in {} } }
        return controller
    }

    /// The sheet's stack in a window `width` wide, under `root` when given.
    private func hosting(
        _ controller: SoundSheetViewController, width: CGFloat = 375, style: UIUserInterfaceStyle = .light,
        root: UIViewController? = nil, _ body: (UINavigationController) async throws -> Void
    ) async throws {
        let navigation = controller.wrappedInSheet()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: 500))
        window.overrideUserInterfaceStyle = style
        if let size = TextSizeCeiling.testing { window.traitOverrides.preferredContentSizeCategory = size }
        if let root {
            root.addChild(navigation)
            root.view.addSubview(navigation.view)
            navigation.didMove(toParent: root)
            window.rootViewController = root
        } else {
            window.rootViewController = navigation
        }
        window.isHidden = false
        window.layoutIfNeeded()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        try await body(navigation)
    }

    private func wide(_ screen: UIViewController) throws -> (save: StretchedBarLabel, share: StretchedBarLabel) {
        let items = screen.toolbarItems ?? []
        let save = try #require(items.first { $0.identifier == "soundSheet.save" }?.customView as? StretchedBarLabel)
        let share = try #require(items.first { $0.identifier == "soundSheet.share" }?.customView as? StretchedBarLabel)
        return (save, share)
    }

    /// Where the bar puts it: the size it is laid out at, around its centre in
    /// the window. ⚠️ Not its bounds converted: the bar's morph draws the new
    /// item's content growing from 0.7, about that centre.
    private func place(of label: StretchedBarLabel) -> CGRect {
        let centre = label.convert(CGPoint(x: label.bounds.midX, y: label.bounds.midY), to: nil)
        return CGRect(
            x: centre.x - label.bounds.width / 2, y: centre.y - label.bounds.height / 2,
            width: label.bounds.width, height: label.bounds.height
        )
    }

    /// Which toolbar for which sound: "Use this sound" and two icons, or the
    /// two words, on the bar's ordinary glass.
    @Test func theToolbarFollowsWhetherTheSoundCanBeReused() throws {
        let reusable = sheet(reusable: true)
        _ = reusable.wrappedInSheet()
        reusable.loadViewIfNeeded()
        let use = (reusable.toolbarItems ?? []).compactMap(\.identifier)
        #expect(use == ["soundSheet.use", "soundSheet.save", "soundSheet.share"], "\(use)")
        #expect(reusable.bookmarkItem?.customView == nil && reusable.bookmarkItem?.image != nil)

        let kept = sheet()
        _ = kept.wrappedInSheet()
        kept.loadViewIfNeeded()
        let items = kept.toolbarItems ?? []
        #expect(items.compactMap(\.identifier) == ["soundSheet.save", "soundSheet.share"])
        #expect(items.count == 3, "a space holding a place empty")
        for item in items where item.identifier != nil {
            #expect(item.style != .prominent, "pink: \(item.identifier ?? "")")
            #expect(!item.hidesSharedBackground, "a glass of its own: \(item.identifier ?? "")")
        }
        let (save, share) = try wide(kept)
        #expect(save.title == "Save" && save.image != nil && save.accessibilityLabel == "Save sound")
        #expect(share.title == "Share" && share.image != nil && share.accessibilityLabel == "Share sound")
    }

    /// Half the bar each, before and after saving, and no word cut, up to the
    /// app's largest text.
    @Test(arguments: [CGFloat(320), 375, 440], [UIContentSizeCategory.large, .extraExtraExtraLarge])
    func bothButtonsHaveOneWidth(width: CGFloat, textSize: UIContentSizeCategory) async throws {
        try await TextSizeCeiling.$testing.withValue(textSize) {
            for style in [UIUserInterfaceStyle.light, .dark] {
                let controller = sheet()
                try await hosting(controller, width: width, style: style) { navigation in
                    @MainActor func check(_ state: String) throws -> CGRect {
                        let (save, share) = try wide(controller)
                        navigation.view.layoutIfNeeded()
                        navigation.toolbar.layoutIfNeeded()
                        let left = place(of: save), right = place(of: share)
                        #expect(abs(left.width - right.width) < 0.5, "\(state): \(left.width) and \(right.width)")
                        #expect(abs(left.minX - (width - right.maxX)) < 1, "\(state): \(left) and \(right) don't fill the bar")
                        #expect(!save.debugWordIsCut && !share.debugWordIsCut, "\(state): a word is cut")
                        return left
                    }
                    let before = try check("Save")
                    #expect(before.width > width / 4, "guard: laid out, \(before)")
                    controller.debugToggleSaved()
                    let after = try check("Saved")
                    #expect(abs(after.width - before.width) < 0.5 && abs(after.minX - before.minX) < 0.5, "it moved: \(before) to \(after)")
                }
            }
        }
    }

    /// Saved: the gold star and "Saved", on the sheet and on the section
    /// pushed from it; then back. Beside its word the bar morphs a NEW item under
    /// the same identifier; the star alone keeps its item (#3179). Nothing else
    /// of the run changes hands.
    @Test(arguments: [false, true])
    func savingChangesTheSaveItemAloneOnBothScreens(reusable: Bool) async throws {
        let controller = sheet(tiles: 23, reusable: reusable)
        try await hosting(controller) { navigation in
            controller.reveal.set(0)
            controller.showSection(.popular)
            let screens: [UIViewController] = [controller, try #require(controller.pushedGallery)]
            @MainActor func save(_ screen: UIViewController) throws -> UIBarButtonItem {
                try #require(screen.toolbarItems?.first { $0.identifier == "soundSheet.save" })
            }
            let here = try save(screens[0]), there = try save(screens[1])
            #expect(here !== there, "a bar item lives in one bar")

            for saved in [true, false, true] {
                let before = screens.map { $0.toolbarItems ?? [] }
                controller.debugToggleSaved()
                #expect(controller.savedSounds.isSaved("clip-01") == saved)
                for (screen, old) in zip(screens, before) {
                    let now = screen.toolbarItems ?? []
                    #expect(now.map(\.identifier) == old.map(\.identifier))
                    for (new, old) in zip(now, old) {
                        #expect((new === old) == (reusable || new.identifier != "soundSheet.save"), "\(new.identifier ?? "space")")
                    }
                    let item = try save(screen)
                    let label = item.customView as? StretchedBarLabel
                    #expect((label == nil) == reusable)
                    let spoken = label?.accessibilityLabel ?? item.accessibilityLabel
                    #expect(spoken == (saved ? "Sound saved" : "Save sound"))
                    let star = label?.image ?? item.image
                    #expect(star?.renderingMode == (saved ? .alwaysOriginal : .alwaysTemplate), "not the state's star")
                    if let label { #expect(label.title == (saved ? "Saved" : "Save")) }
                }
            }
        }
    }

    /// The star alone fills in place when it is tapped (#3179): its item is
    /// kept, ten taps end on the right state, and the bar of the section pushed
    /// over the sheet changes still. Share has no animation (the owner,
    /// 2026-12-27).
    @Test func theStarAlonePlaysItsAnimationAndShareStaysStill() async throws {
        let controller = sheet(tiles: 23, reusable: true)
        try await hosting(controller) { _ in
            controller.reveal.set(0)
            controller.showSection(.popular)
            @MainActor func item(_ id: String, _ screen: UIViewController) throws -> UIBarButtonItem {
                try #require(screen.toolbarItems?.first { $0.identifier == id })
            }
            let section = try #require(controller.pushedGallery)
            let star = try item("soundSheet.save", controller), other = try item("soundSheet.save", section)
            star.primaryAction?.performWithSender(star, target: nil)
            #expect(controller.savedSounds.isSaved("clip-01") && star.animatedIcon?.isMoving == true)
            #expect(star.accessibilityLabel == "Sound saved")
            #expect(other.animatedIcon?.isMoving == false && other.image?.renderingMode == .alwaysOriginal)
            for _ in 0 ..< 9 { star.primaryAction?.performWithSender(star, target: nil) }
            #expect(!controller.savedSounds.isSaved("clip-01"))
            #expect(try item("soundSheet.save", controller) === star)
            let share = try item("soundSheet.share", controller)
            #expect(share.animatedIcon == nil)
        }
    }

    /// Beside its word the star plays on the item that takes the tapped one's
    /// place; one saved from elsewhere arrives still.
    @Test func theWideStarPlaysOnTheItemThatFollows() async throws {
        let controller = sheet()
        try await hosting(controller) { navigation in
            controller.debugToggleSaved()
            navigation.view.layoutIfNeeded()
            #expect(try !wide(controller).save.debugGlyphMoves, "nobody tapped")
            try wide(controller).save.debugTap()
            navigation.view.layoutIfNeeded()
            let (save, share) = try wide(controller)
            #expect(save.title == "Save" && save.debugGlyphMoves && !share.debugGlyphMoves)
        }
    }

    /// Tapped again before the bar is done: the last tap is what is shown, and
    /// the two halves are still halves.
    @Test func quickTapsEndOnTheLastOne() async throws {
        let controller = sheet()
        try await hosting(controller, width: 375) { navigation in
            for _ in 0..<5 {
                try wide(controller).save.debugTap()
                navigation.view.layoutIfNeeded()
                let (save, share) = try wide(controller)
                #expect(abs(save.bounds.width - share.bounds.width) < 0.5, "\(save.bounds.width), \(share.bounds.width)")
            }
            #expect(try wide(controller).save.title == "Saved")
        }
    }

    /// A guest who taps Save signs up first, and the sound is saved after.
    @Test func aGuestSignsUpBeforeSaving() async throws {
        for joins in [false, true] {
            let gate = AskedGate(answer: joins)
            let controller = sheet()
            try await hosting(controller, root: GateHolder(gate: gate)) { _ in
                try wide(controller).save.debugTap()
                #expect(!controller.savedSounds.isSaved("clip-01"), "saved before the sign-up")
                #expect(await settle { gate.asked != nil })
                #expect(gate.asked == .saveSound)
                if joins {
                    #expect(await settle { controller.savedSounds.isSaved("clip-01") })
                } else {
                    for _ in 0..<20 { await Task.yield() }
                    #expect(!controller.savedSounds.isSaved("clip-01"), "saved without the sign-up")
                }
            }
        }
    }
}

/// A guest's gate: it remembers what was asked, and answers.
@MainActor
private final class AskedGate: MemberGating {
    let isMember = false
    private(set) var asked: GatedAction?
    private let answer: Bool

    init(answer: Bool) { self.answer = answer }

    func requireMember(for action: GatedAction) async -> Bool {
        asked = action
        return answer
    }
}

private final class GateHolder: UIViewController, MemberGateProviding {
    let memberGate: any MemberGating

    init(gate: any MemberGating) {
        memberGate = gate
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}
