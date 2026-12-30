import DesignSystem
import Testing
import UIKit
@testable import EmoteKit

/// What the viewer gives on the rail and in the library (#3216): a tap gives an
/// emote or takes it back, a long press repeats it, with its tint, its badge and
/// its count; both stay open and read one state, and every way of closing is
/// told once.
@MainActor
@Suite(.serialized, .sharesMainThread)
struct ReactionTapAndHoldTests {
    typealias Stage = ReactionOverlayStage

    /// A host: the viewer's reactions, and how often it was told.
    @MainActor private final class Host {
        var given = ViewerReactions.none
        var taps = 0
        var closes = 0
        var refuses = false

        init(_ overlay: ReactionRailOverlay) {
            overlay.onTap = { [weak self] emote in
                guard let self, !self.refuses else { return nil }
                taps += 1
                given = given.tapped(emote.id)
                return given
            }
            overlay.onRepeat = { [weak self] emote, times in
                guard let self, !self.refuses else { return nil }
                given = given.giving(emote.id, times: times)
                return given
            }
            overlay.onDismiss = { [weak self] in self?.closes += 1 }
        }
    }

    private func items() -> [ReactionRailItem] {
        let emotes = Stage.reactions(8).map(\.emote).filter { $0.id != ViewerReactions.heartID }
        let heart = EmoteCatalog.shared.emote(id: ViewerReactions.heartID)
        return (heart.map { [ReactionRailItem(emote: $0, count: 14, isMine: false, isLike: true)] } ?? [])
            + emotes.enumerated().map { ReactionRailItem(emote: $0.element, count: $0.offset < 4 ? 10 : nil) }
    }

    private func slot(_ stage: Stage, _ index: Int) -> ReactionRailSlot { stage.overlay.rail.slots[index] }

    /// The middle of emote `index` on the rail, in the bubble's space.
    private func centre(_ stage: Stage, _ index: Int) -> CGPoint {
        stage.inBubble(CGPoint(x: stage.railEmotes[index].midX, y: stage.railEmotes[index].midY))
    }

    /// 10 → 11 → 10, the tint with it, no badge; ❤️ the same. Nothing closes.
    @Test(arguments: [0, 1]) func aTapIsASwitchOnTheRail(_ index: Int) throws {
        let stage = Stage(.low)
        defer { stage.close() }
        let host = Host(stage.overlay)
        let items = items()
        stage.open(items)
        let base = try #require(items[index].count)
        let slot = slot(stage, index)
        for times in [1, 0, 1] {
            stage.overlay.rail.debugTap(index)
            #expect(slot.countLabel.text == "\(base + times)")
            #expect(slot.mine.isHidden == (times == 0) && slot.badge.isHidden)
            #expect(slot.accessibilityTraits.contains(.selected) == (times > 0))
        }
        #expect(host.taps == 3 && stage.overlay.isPresented && host.closes == 0)
    }

    /// Held and lifted where it is: ×2, then ×3, each with its badge clear of
    /// the count; a tap then takes it all back.
    @Test(arguments: [0, 1]) func aLongPressRepeatsOnTheRail(_ index: Int) throws {
        let stage = Stage(.low)
        defer { stage.close() }
        let host = Host(stage.overlay)
        let items = items()
        stage.open(items)
        let base = try #require(items[index].count)
        let slot = slot(stage, index)
        for times in [2, 3] {
            #expect(stage.overlay.debugHold(at: centre(stage, index)))
            stage.overlay.rail.layoutIfNeeded()
            slot.layoutIfNeeded()
            #expect(slot.countLabel.text == "\(base + times)" && !slot.mine.isHidden)
            #expect(!slot.badge.isHidden && slot.badge.times == times)
            #expect(slot.badge.frame.maxY <= slot.countLabel.frame.minY, "the badge is on the count")
            #expect(slot.badge.frame.intersects(slot.tile.frame) && slot.bounds.contains(slot.badge.frame))
            #expect(slot.accessibilityValue?.contains(times == 2 ? "twice" : "three times") == true)
            #expect(stage.overlay.debugRepeats == nil, "the bubble stays")
        }
        #expect(host.taps == 0 && host.given.count == 3 && stage.overlay.isPresented)
        stage.overlay.rail.debugTap(index)
        #expect(host.given.isEmpty && slot.countLabel.text == "\(base)" && slot.badge.isHidden)
    }

    /// Slid to the other choice, away, and back: what is under the finger as it
    /// lifts is given, nothing when it is away.
    @Test func theFingerChoosesAndSlidingAwayGivesNothing() throws {
        let stage = Stage(.low)
        defer { stage.close() }
        let host = Host(stage.overlay)
        stage.open(items())
        let overlay = stage.overlay, start = centre(stage, 2)
        overlay.debugHold(at: start, lifts: false)
        let bubble = try #require(overlay.debugRepeats)
        #expect(bubble.choices == [2, 3] && bubble.chosen == 2)
        #expect(bubble.frame.maxY < stage.railEmotes[2].minY, "on the emote")
        // Drawn as they will stand, three wider than two.
        let widths = try #require(overlay.repeats.press?.bar.debugPictures.map(\.size.width))
        #expect(widths == [2, 3].map { ViewerReactionsLayout.repeats.size(count: $0).width })
        let three = stage.inBubble(CGPoint(x: bubble.frame.maxX - 20, y: bubble.frame.midY))
        let away = stage.inBubble(CGPoint(x: bubble.frame.maxX - 20, y: 200))
        overlay.holdChanged(.changed, at: three)
        #expect(overlay.debugRepeats?.chosen == 3)
        overlay.holdChanged(.changed, at: away)
        #expect(overlay.debugRepeats?.chosen == nil)
        overlay.holdChanged(.ended, at: away)
        #expect(host.given.isEmpty && overlay.debugRepeats == nil && overlay.isPresented)
        overlay.debugHold(at: start, slidTo: [three])
        #expect(host.given.count == 3)
        // The press taken over by something else: nothing given.
        overlay.debugHold(at: centre(stage, 3), lifts: false)
        overlay.holdChanged(.cancelled, at: start)
        #expect(host.given.count == 3 && overlay.debugRepeats == nil)
    }

    /// ×2 alone beside one other emote; beside two, nothing comes up.
    @Test func theChoicesFollowWhatIsLeft() {
        let stage = Stage(.low)
        defer { stage.close() }
        let host = Host(stage.overlay)
        stage.open(items())
        let overlay = stage.overlay
        overlay.rail.debugTap(1)
        overlay.debugHold(at: centre(stage, 2), lifts: false)
        #expect(overlay.debugRepeats?.choices == [2] && overlay.debugRepeats?.chosen == 2)
        overlay.holdChanged(.cancelled, at: .zero)
        overlay.rail.debugTap(2)
        overlay.debugHold(at: centre(stage, 3), lifts: false)
        let shake = slot(stage, 3).tile.layer.animation(forKey: StakeReceipt.shakeKey)
        #expect(overlay.debugRepeats == nil && shake != nil)
        overlay.holdChanged(.ended, at: .zero)
        #expect(host.given.count == 2)
    }

    /// A press off the emotes, on the arrow, with a drag under way or on a rail
    /// that repeats nothing is not the emotes'.
    @Test func onlyAnEmoteIsHeld() {
        let stage = Stage(.low)
        defer { stage.close() }
        let host = Host(stage.overlay)
        stage.open(items())
        let overlay = stage.overlay, first = centre(stage, 0)
        #expect(overlay.canHold(at: first))
        #expect(!overlay.canHold(at: CGPoint(x: overlay.arrow.frame.midX, y: overlay.arrow.frame.midY)))
        #expect(!overlay.canHold(at: stage.inBubble(CGPoint(x: 220, y: 300))))
        overlay.debugDrag(by: -8)
        #expect(!overlay.canHold(at: first))
        overlay.debugEndDrag()
        overlay.debugSettle()
        overlay.onRepeat = nil
        #expect(!overlay.canHold(at: first) && host.closes == 0)
    }

    /// The page left with the finger still down: the bubble goes, nothing given.
    @Test func leavingMidPressGivesNothing() {
        let stage = Stage(.low)
        defer { stage.close() }
        let host = Host(stage.overlay)
        stage.open(items())
        stage.overlay.debugHold(at: centre(stage, 1), lifts: false)
        stage.overlay.pageLeft()
        #expect(stage.overlay.debugRepeats == nil && host.given.isEmpty && host.closes == 1)
        stage.overlay.holdChanged(.ended, at: .zero)
        #expect(host.given.isEmpty)
    }

    /// Said over the first emote given, and never again: once shown, or once a
    /// long press was used.
    @Test func theHintIsSaidOnce() throws {
        for holdsFirst in [false, true] {
            let name = "hold-hint-\(UUID().uuidString)"
            let defaults = try #require(UserDefaults(suiteName: name))
            defer { defaults.removePersistentDomain(forName: name) }
            let stage = Stage(.low)
            defer { stage.close() }
            let host = Host(stage.overlay)
            stage.overlay.saysHoldOnce(in: defaults)
            stage.open(items())
            if holdsFirst {
                stage.overlay.debugHold(at: centre(stage, 1))
                stage.overlay.rail.debugTap(1)
            }
            stage.overlay.rail.debugTap(1)
            #expect(stage.overlay.debugHint == (holdsFirst ? nil : "Hold to give 2 or 3"))
            stage.overlay.rail.debugTap(1)
            stage.overlay.rail.debugTap(1)
            #expect(stage.overlay.debugHint == nil && host.given.count == 1, "said again")
        }
    }

    /// VoiceOver: the repeats left, by name, giving as the press does.
    @Test func voiceOverHasTheRepeatsAsActions() throws {
        let stage = Stage(.low)
        defer { stage.close() }
        let host = Host(stage.overlay)
        stage.open(items())
        let slot = slot(stage, 1)
        #expect(slot.accessibilityCustomActions?.map(\.name) == ["Give twice", "Give three times"])
        let twice = try #require(slot.accessibilityCustomActions?.first)
        #expect(twice.actionHandler?(twice) == true && host.given.count == 2)
        #expect(slot.accessibilityCustomActions?.map(\.name) == ["Give three times"])
        #expect(self.slot(stage, 2).accessibilityCustomActions?.isEmpty == true)
    }

    /// The page's own interface dims with the rail and comes back whole,
    /// whatever closed it.
    @Test func thePageDimsWithTheRail() {
        let stage = Stage(.low)
        defer { stage.close() }
        stage.open(items())
        #expect(abs(stage.surroundings - 0.35) < 0.001)
        stage.overlay.dismiss()
        stage.overlay.debugSettle()
        #expect(stage.surroundings == 1)
        stage.open(items())
        stage.overlay.pageLeft()
        #expect(stage.surroundings == 1)
    }

    /// The oldest loses its tint and its count as the fourth emote comes.
    @Test func aFourthEmoteTakesTheOldestsPlaceOnTheRail() {
        let stage = Stage(.low)
        defer { stage.close() }
        let host = Host(stage.overlay)
        stage.open(items())
        for index in 1...4 { stage.overlay.rail.debugTap(index) }
        #expect(stage.overlay.rail.items[1...4].map(\.times) == [0, 1, 1, 1])
        #expect((1...4).map { slot(stage, $0).countLabel.text } == ["10", "11", "11", "11"])
        #expect(host.given.count == 3)
        // One nobody had given counts from the viewer's, and is free again.
        stage.overlay.rail.debugTap(5)
        #expect(slot(stage, 5).countLabel.text == "1")
        stage.overlay.rail.debugTap(5)
        #expect(slot(stage, 5).countLabel.text == nil && stage.overlay.rail.items[5].count == nil)
    }

    /// A tap that gave nothing (a guest's) changes nothing.
    @Test func aRefusedTapMovesNothing() {
        let stage = Stage(.low)
        defer { stage.close() }
        let host = Host(stage.overlay)
        host.refuses = true
        stage.open(items())
        let before = stage.overlay.rail.items
        stage.overlay.rail.debugTap(1)
        #expect(stage.overlay.rail.items == before && slot(stage, 1).mine.isHidden)
    }

    /// The library shows what the rail gave, the rail what the library gave,
    /// both ways, however often it opens; an emote outside the row wears the
    /// same tint and badge on its own tile.
    @Test(arguments: Stage.Page.allCases) func theRailAndTheLibraryShareOneState(_ page: Stage.Page) throws {
        let stage = Stage(page, reducesMotion: true)
        defer { stage.close() }
        let host = Host(stage.overlay)
        stage.open(items())
        let overlay = stage.overlay
        overlay.rail.debugTap(1)
        overlay.expand()
        overlay.debugSettle()
        let picker = try #require(overlay.debugPanel)
        picker.collectionView.layoutIfNeeded()
        let cell = picker.collectionView.cellForItem(at: IndexPath(item: 1, section: 0))
        let first = try #require(cell as? ReactionPanelCell)
        #expect(first.slot.countLabel.text == "11" && !first.slot.mine.isHidden)
        // The rail's own long press, on the library's tile.
        let square = try #require(stage.panelEmote(1))
        #expect(overlay.debugHold(at: stage.inBubble(CGPoint(x: square.midX, y: square.midY))))
        #expect(first.slot.countLabel.text == "12" && first.slot.badge.times == 2)
        #expect(overlay.rail.items[1].times == 2, "the rail did not hear the library")

        let row = Set(overlay.rail.items.map(\.emote.id))
        let path = try #require(picker.sections.enumerated().dropFirst().lazy.compactMap { section, content in
            content.emotes.firstIndex { !row.contains($0.id) }.map { IndexPath(item: $0, section: section) }
        }.first)
        let tile = try #require(picker.collectionView.cellForItem(at: path) as? EmoteTileCell)
        overlay.debugPick(at: path)
        #expect(tile.givenMark?.times == 1 && tile.accessibilityTraits.contains(.selected))
        #expect(tile.accessibilityCustomActions?.isEmpty == true && first.accessibilityCustomActions?.isEmpty == true)
        #expect(host.given.count == 3 && overlay.isPresented && overlay.isExpanded)

        overlay.debugTapArrow()
        overlay.debugSettle()
        #expect(!overlay.isExpanded && overlay.rail.debugCountText(1) == "12")
        overlay.expand()
        overlay.debugSettle()
        picker.collectionView.layoutIfNeeded()
        let again = picker.sections.enumerated().dropFirst().lazy.compactMap { section, content -> EmoteTileCell? in
            guard let item = content.emotes.firstIndex(where: { $0.id == host.given.given[2] }) else { return nil }
            return picker.collectionView.cellForItem(at: IndexPath(item: item, section: section)) as? EmoteTileCell
        }.first
        #expect(again?.givenMark?.times == 1, "the library forgot it")
        #expect(host.closes == 0)
    }

    enum Way: CaseIterable, Sendable { case outside, escape, pageLeft, dismissed }

    /// Every way of closing tells the host once, from the rail and from the
    /// library, whatever was tapped before.
    @Test(arguments: Way.allCases, [false, true])
    func everyCloseIsToldOnce(_ way: Way, fromLibrary: Bool) {
        let stage = Stage(.high)
        defer { stage.close() }
        let host = Host(stage.overlay)
        stage.open(items())
        let overlay = stage.overlay
        overlay.rail.debugTap(1)
        if fromLibrary {
            overlay.expand()
            overlay.debugSettle()
        }
        switch way {
        case .outside: overlay.debugTapOutside()
        case .escape: _ = overlay.debugEscape()
        case .pageLeft: overlay.pageLeft()
        case .dismissed: overlay.dismiss()
        }
        overlay.debugSettle()
        overlay.dismiss()
        overlay.debugSettle()
        #expect(host.closes == 1 && !overlay.isPresented && host.given.count == 1)
    }
}
