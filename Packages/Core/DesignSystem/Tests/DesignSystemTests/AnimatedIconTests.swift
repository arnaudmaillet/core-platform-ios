import Testing
import UIKit
@testable import DesignSystem

/// The rules of an icon's motion (#3179), on a clock the test moves by hand.
@MainActor
struct AnimatedIconTests {
    /// Moves the playhead when it is told, never by itself.
    final class HandClock: IconClock {
        private var tick: ((TimeInterval) -> Void)?
        var isRunning: Bool { tick != nil }
        func start(_ tick: @escaping (TimeInterval) -> Void) { self.tick = tick }
        func stop() { tick = nil }
        /// `images` of the animation.
        func step(_ images: Double) { tick?(images / IconMotion.imagesPerSecond) }
    }

    private let clock = HandClock()

    private func icon(_ symbol: AnimatedIcon.Symbol = .heart, role: SymbolRole = .control, shows isOn: Bool = false) -> AnimatedIcon {
        let icon = AnimatedIcon(symbol, role: role, clock: clock)
        icon.reducesMotion = { false }
        icon.show(isOn: isOn, of: "a")
        return icon
    }

    /// Every icon's files are there, and an on/off icon has both ways.
    @Test(arguments: AnimatedIcon.Symbol.allCases)
    func everyIconHasItsMotions(_ symbol: AnimatedIcon.Symbol) throws {
        let names = Set(try #require(IconMotion.of(symbol)).motions.keys)
        switch symbol {
        case .heart, .star: #expect(names == ["fill", "empty", "fillOverMedia", "emptyOverMedia"])
        case .bell, .pin: #expect(names == ["fill", "empty"])
        case .comment, .home, .messages, .settings, .location, .openComments, .qrcode, .link, .cameraFlip:
            #expect(names == ["tap"])
        case .posts, .liked, .saved, .reposts, .tagged, .activity, .channels: #expect(names == ["tap", "tapOutline"])
        }
    }

    /// Over media the same motion is drawn with a full shape (#3282): as long, and
    /// each layer in and out at the same images.
    @Test(arguments: [AnimatedIcon.Symbol.heart, .star], ["fill", "empty"])
    func overMediaTheMotionIsTheSame(_ symbol: AnimatedIcon.Symbol, _ name: String) throws {
        let motions = try #require(IconMotion.of(symbol)).motions
        let plain = try #require(motions[name]), over = try #require(motions[name + "OverMedia"])
        #expect(plain.frames == over.frames && plain.pace == over.pace)
    }

    // MARK: Only a tap

    @Test func aStateThatComesFromTheServerMovesNothing() {
        let icon = icon()
        #expect(!icon.show(isOn: true, of: "a"))
        #expect(!icon.isMoving && !clock.isRunning)
    }

    @Test func aTapPlaysThePassageToTheNewState() {
        let icon = icon()
        icon.tapped()
        #expect(icon.show(isOn: true, of: "a"))
        #expect(icon.playhead == 0, "it starts on the image that was there")
        var rested = 0
        icon.onRest = { rested += 1 }
        for _ in 0 ..< 41 { clock.step(1) }
        #expect(icon.isMoving && rested == 0)
        clock.step(1)
        #expect(!icon.isMoving && rested == 1 && !clock.isRunning)
    }

    /// A tap that changes nothing (a guest's sign-up sheet) leaves no motion
    /// for the state that comes later.
    @Test func theDoorShutsWithItsTurn() async {
        let icon = icon()
        icon.tapped()
        #expect(icon.answersTap)
        for _ in 0 ..< 50 where icon.answersTap { await Task.yield() }
        #expect(!icon.answersTap)
        #expect(!icon.show(isOn: true, of: "a"))
    }

    /// The bell's store writes in a later turn: its news finds the passage
    /// under way and leaves it alone; a refusal takes it back, still.
    @Test func theStoresLaterNewsLeavesThePassageAlone() async {
        let icon = icon(.bell)
        icon.tapped()
        icon.show(isOn: true, of: "a")
        for _ in 0 ..< 50 { await Task.yield() }
        clock.step(10)
        #expect(icon.show(isOn: true, of: "a") && icon.playhead == 10)
        #expect(!icon.show(isOn: false, of: "a") && !icon.isMoving, "a refusal is no tap")
    }

    // MARK: A second tap

    @Test func aSecondTapTurnsThePassageRoundWithoutAJump() throws {
        let icon = icon()
        icon.tapped()
        icon.show(isOn: true, of: "a")
        clock.step(10)
        let before = try #require(icon.playhead)
        icon.tapped()
        #expect(icon.show(isOn: false, of: "a"))
        #expect(icon.playhead == before, "the turn starts from the image on screen")
        clock.step(1)
        #expect(try #require(icon.playhead) < before)
        clock.step(10)
        #expect(!icon.isMoving, "it is back where it started")
    }

    @Test(arguments: [9, 10], [1.0, 5.0])
    func quickTapsEndOnTheLastState(_ taps: Int, _ imagesBetween: Double) {
        let icon = icon()
        var drawn: [Double] = []
        icon.onFrame = { [unowned icon] in drawn.append(icon.playhead ?? -1) }
        var isOn = false
        for _ in 0 ..< taps {
            isOn.toggle()
            icon.tapped()
            #expect(icon.show(isOn: isOn, of: "a"))
            clock.step(imagesBetween)
        }
        for (one, next) in zip(drawn, drawn.dropFirst()) where one > 0 && next > 0 {
            #expect(abs(next - one) <= imagesBetween * AnimatedIcon.rewind, "a jump: \(one) → \(next)")
        }
        for _ in 0 ..< 60 { clock.step(1) }
        #expect(!icon.isMoving)
        // The state shown is the last tap's: showing it again is no news.
        icon.tapped()
        #expect(!icon.show(isOn: isOn, of: "a"))
    }

    /// #3221: at any image, by a straight cut, and with no rest in between: the
    /// host would put today's symbol back for one image.
    @Test func aPlainIconStartsAgainAtEveryTap() {
        let icon = icon(.comment)
        var drawn: [Double] = [], rested = 0
        icon.onFrame = { [unowned icon] in drawn.append(icon.playhead ?? -1) }
        icon.onRest = { rested += 1 }
        icon.tapped()
        clock.step(20)
        icon.tapped()
        #expect(icon.playhead == 0 && drawn == [0, 20, 0] && rested == 0)
        clock.step(22)
        #expect(icon.playhead == 22, "the second tap plays it whole")
        for _ in 0 ..< 60 { clock.step(1) }
        #expect(!icon.isMoving && !clock.isRunning && rested == 1)
        icon.tapped()
        #expect(icon.isMoving)
    }

    @Test(arguments: [1.0, 7.0, 20.0])
    func tenQuickTapsOnAPlainIconEndAtRest(_ imagesBetween: Double) {
        let icon = icon(.home)
        var rested = 0
        icon.onRest = { rested += 1 }
        for tap in 1 ... 10 {
            icon.tapped()
            #expect(icon.playhead == 0 && icon.debugStarts == tap)
            clock.step(imagesBetween)
        }
        for _ in 0 ..< 60 { clock.step(1) }
        #expect(!icon.isMoving && !clock.isRunning && rested == 1)
    }

    /// A state, a page or a reused cell never starts a plain icon, nor starts
    /// it again.
    @Test func aStateShownIsNoTapOnAPlainIcon() {
        let icon = icon(.comment)
        icon.show(isOn: true, of: "a")
        #expect(!icon.isMoving && icon.debugStarts == 0)
        icon.tapped()
        clock.step(10)
        icon.show(isOn: true, of: "a")
        #expect(icon.playhead == 10 && icon.debugStarts == 1)
    }

    // MARK: What stops it

    @Test func aPageChangeHalfwayStopsIt() {
        let icon = icon()
        icon.tapped()
        icon.show(isOn: true, of: "a")
        clock.step(10)
        var rested = 0
        icon.onRest = { rested += 1 }
        #expect(!icon.show(isOn: true, of: "b"), "the same state, another post")
        #expect(!icon.isMoving && rested == 1)
    }

    /// A reused cell bound to a post in the other state, in a tap's own turn.
    @Test func aReusedCellNeverMoves() {
        let icon = icon()
        icon.tapped()
        #expect(!icon.show(isOn: true, of: "b"))
        #expect(!icon.isMoving)
    }

    @Test func theServersOtherStateStopsItAtOnce() async {
        let icon = icon()
        icon.tapped()
        icon.show(isOn: true, of: "a")
        clock.step(5)
        icon.stop()
        #expect(!icon.isMoving)
    }

    /// The same state said again (a count's refresh) leaves it moving.
    @Test func theSameStateAgainLeavesItMoving() {
        let icon = icon()
        icon.tapped()
        icon.show(isOn: true, of: "a")
        clock.step(5)
        #expect(icon.show(isOn: true, of: "a"))
        #expect(icon.playhead == 5)
    }

    @Test func reduceMotionShowsTheStateWithoutMoving() {
        let icon = icon()
        icon.reducesMotion = { true }
        icon.tapped()
        #expect(!icon.answersTap)
        #expect(!icon.show(isOn: true, of: "a"))
        #expect(!icon.isMoving)
        let plain = AnimatedIcon(.comment, role: .control, clock: clock)
        plain.reducesMotion = { true }
        plain.tapped()
        plain.tapped()
        #expect(!plain.isMoving && plain.debugStarts == 0)
    }

    /// Low Power Mode, or Reduce Motion, turned on halfway.
    @Test func reduceMotionHalfwayStopsIt() {
        let icon = icon()
        icon.tapped()
        icon.show(isOn: true, of: "a")
        clock.step(5)
        icon.reducesMotion = { true }
        clock.step(1)
        #expect(!icon.isMoving && !clock.isRunning)
    }
}
