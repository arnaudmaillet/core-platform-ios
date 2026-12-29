import Metal
import Testing
import UIKit
@testable import DesignSystem

/// The pill the viewer sees (`SelectorLiquidLens`, #1748): the flat fill on
/// the model at rest; the Liquid Glass lens on a press of the selected
/// segment and in a tap's flight, with the native control's measured lift,
/// rest and flight; anything that is not a travel snaps.
@MainActor
struct PagedTabBarPillMotionTests {
    private func bar() -> PagedTabBar {
        let bar = PagedTabBar(titles: ["Activity", "Gallery", "Short"], style: .floating)
        bar.frame = CGRect(x: 0, y: 0, width: 360, height: PagedTabBar.Style.floating.height)
        bar.layoutIfNeeded()
        bar.debugEndPillLayout()
        return bar
    }

    /// The pill as drawn, in the viewport (the model's space there).
    private func drawn(_ bar: PagedTabBar) -> CGRect {
        bar.debugPillBodyFrame.offsetBy(dx: -bar.debugStripOffset, dy: 0)
    }

    @Test func atRestThePillIsTheFlatFillOnTheModel() {
        let bar = bar()
        let model = bar.debugPillInViewport
        #expect(!bar.debugPillIsLifted)
        #expect(bar.debugPillFill == 1)
        #expect(!bar.debugPillShowsGlass)
        // Idle: no display link ticking.
        #expect(!bar.debugPillIsMoving)
        #expect(abs(drawn(bar).midX - model.midX) < 0.5 && abs(drawn(bar).width - model.width) < 0.5)
    }

    @Test func swipedPagesKeepThePillOnTheModelAndFlexIt() {
        let bar = bar()
        bar.debugLetPillMove(true)
        bar.setProgress(0.1)
        bar.debugAdvancePill(frames: 2)
        bar.setProgress(0.3)
        let model = bar.debugPillInViewport
        #expect(abs(drawn(bar).midX - model.midX) < 2, "on the model at once: \(drawn(bar).midX) vs \(model.midX)")
        bar.debugAdvancePill(frames: 4)
        #expect(abs(drawn(bar).width - model.width) > 0.5, "the acceleration flexes it: \(drawn(bar).width) vs \(model.width)")
        #expect(bar.debugPillIsMoving)
        #expect(!bar.debugPillIsLifted, "a swipe does not lift the lens")

        let frames = bar.debugRunPillToRest()
        #expect(frames < 300, "the flex dies away: \(frames)")
        let plain = drawn(bar)
        #expect(abs(plain.width - model.width) < 0.5 && abs(plain.midX - model.midX) < 0.5, "plain again: \(plain) vs \(model)")
        #expect(!bar.debugPillIsMoving)
    }

    /// The owner's recording (#3225): while the strip morphed into the
    /// profile's bar, layouts moved its tabs on every frame. The lens read
    /// them as speed: the pill was pressed to 28 pt and pulled off its title,
    /// then put right in one frame.
    @Test func aLayoutThatMovesTheTabsNeverFlexesThePill() {
        var model = CGRect(x: 4, y: 4, width: 126, height: 36)
        let lens = SelectorLiquidLens(tint: .gray) { model }
        lens.mayAnimate = { true }
        lens.debugClock = 0
        lens.modelMoved()
        func isOn(_ model: CGRect, _ lens: SelectorLiquidLens) -> Bool {
            let drawn = lens.lensFrame
            return abs(drawn.midX - model.midX) < 0.05 && abs(drawn.midY - model.midY) < 0.05
                && abs(drawn.width - model.width) < 0.05 && abs(drawn.height - model.height) < 0.05
        }
        for frame in 1...36 {
            // Faster and faster, as a bar's spring leaves.
            model.size.width = 126 + CGFloat(frame * frame) / 40
            model.origin.x = 4 + CGFloat(frame * frame) / 60
            lens.modelMoved(travels: false)
            #expect(isOn(model, lens), "frame \(frame): drawn at \(lens.lensFrame), not \(model)")
            lens.advance(by: 1 / 120)
            #expect(isOn(model, lens), "frame \(frame), a tick later: \(lens.lensFrame), not \(model)")
        }
        // The next swipe flexes it from the size it has.
        for _ in 0..<4 {
            model.origin.x += 3
            lens.modelMoved()
            lens.advance(by: 1 / 120)
            #expect(abs(lens.lensFrame.width - model.width) < model.width * 0.2, "\(lens.lensFrame) of \(model)")
        }
    }

    /// A layout in the middle of a swipe carries the pill and leaves the
    /// swipe's own flex alone.
    @Test func aLayoutInTheMiddleOfASwipeKeepsTheFlex() {
        let bar = bar()
        bar.debugLetPillMove(true)
        bar.setProgress(0.1)
        bar.debugAdvancePill(frames: 2)
        bar.setProgress(0.3)
        bar.debugAdvancePill(frames: 4)
        let flex = drawn(bar).width - bar.debugPillInViewport.width
        let drift = drawn(bar).midX - bar.debugPillInViewport.midX
        bar.setBadge(100, at: 0)
        bar.layoutIfNeeded()
        bar.debugEndPillLayout()
        #expect(abs(flex) > 0.5)
        #expect(abs(drawn(bar).width - bar.debugPillInViewport.width - flex) < 0.5, "the flex went with the layout")
        #expect(abs(drawn(bar).midX - bar.debugPillInViewport.midX - drift) < 0.5, "the layout pulled the pill")
    }

    @Test func aMoveThatIsNotATravelSnaps() {
        let bar = bar()
        bar.debugLetPillMove(true)
        bar.setProgress(1)
        bar.debugRunPillToRest()

        bar.frame.size.width = 390
        bar.layoutIfNeeded()
        #expect(!bar.debugPillIsMoving, "a size change is not a travel")
        #expect(abs(drawn(bar).midX - bar.debugPillInViewport.midX) < 0.5)

        bar.setTitles(["Activity", "Gallery", "Short", "Extra"])
        bar.layoutIfNeeded()
        #expect(!bar.debugPillIsMoving, "new titles are not a travel")
        #expect(abs(drawn(bar).midX - bar.debugPillInViewport.midX) < 0.5)
    }

    /// A host placing its pages in code (a restore, a deep link) jumps the
    /// model a whole segment: the pill lands, it is not flung.
    @Test func aJumpOfTheModelLandsThePill() {
        let bar = bar()
        bar.debugLetPillMove(true)
        bar.setProgress(2)
        #expect(!bar.debugPillIsMoving)
        #expect(abs(drawn(bar).midX - bar.debugPillInViewport.midX) < 0.5)
    }

    @Test func reduceMotionNeverLifts() {
        let bar = bar()
        bar.debugLetPillMove(false)
        #expect(bar.debugBeginPillDrag(atViewportX: bar.debugPillInViewport.midX))
        #expect(!bar.debugPillIsLifted)
        bar.debugEndPillDrag()
        bar.debugSimulateTap(at: 2)
        #expect(!bar.debugPillIsLifted)
        #expect(abs(drawn(bar).midX - bar.debugPillInViewport.midX) < 0.5, "it lands at once")
    }

    @Test func aPressOnThePillLiftsTheLensAndTheReleaseRestsIt() {
        let bar = bar()
        bar.debugLetPillMove(true)
        bar.debugLetGlassDraw(true)
        let model = bar.debugPillInViewport
        #expect(bar.debugBeginPillDrag(atViewportX: model.midX))
        #expect(bar.debugPillIsLifted)

        bar.debugAdvancePill(frames: 36)   // 0.3 s: the critical spring's 0.25 s
        #expect(bar.debugPillLift > 0.97, "lifted: \(bar.debugPillLift)")
        #expect(bar.debugPillFill < 0.05, "the fill has faded to clear glass: \(bar.debugPillFill)")
        #expect(bar.debugPillShowsGlass)
        let lifted = drawn(bar)
        // The evenly outset pill, centred on it: 6pt past the capsule's top
        // and bottom, the same outset on the sides. (On screen it then rides
        // the host's live press transform, through the presentation tree.)
        let capsule = bar.debugCapsuleShape.height
        #expect(abs(lifted.height - (capsule + 12)) < 1.5, "6pt past the capsule: \(lifted.height) vs \(capsule)")
        let grown = lifted.height - model.height
        #expect(abs(lifted.width - (model.width + grown)) < 1.5, "the same outset on the sides: \(lifted.width) vs \(model.width)")
        #expect(abs(lifted.midX - model.midX) < 0.5, "centred on the pill")

        bar.debugEndPillDrag()
        bar.debugAdvancePill(frames: 6)    // 0.05 s: inside the 0.1 s hang
        #expect(bar.debugPillLift > 0.9, "it hangs a moment after the release")
        bar.debugRunPillToRest()
        #expect(!bar.debugPillIsLifted && bar.debugPillLift == 0)
        #expect(bar.debugPillFill == 1)
        #expect(!bar.debugPillShowsGlass, "at rest the flat pill shows again")
        #expect(abs(drawn(bar).width - model.width) < 0.5)
    }

    /// Dragged past the last tab, the lens follows the finger a little
    /// (rubber band, native ~9pt for 75pt) and springs back on the release.
    @Test func pastTheLastTabTheLensGivesALittleAndSpringsBack() {
        let bar = bar()
        bar.debugLetPillMove(true)
        bar.select(2)
        bar.debugRunPillToRest()
        let model = bar.debugPillInViewport
        #expect(bar.debugBeginPillDrag(atViewportX: model.midX))
        bar.debugAdvancePill(frames: 60)
        let held = drawn(bar).midX
        bar.debugDragPill(toViewportX: model.midX + 80)
        bar.debugAdvancePill(frames: 60)
        let pulled = drawn(bar).midX - held
        #expect(pulled > 4 && pulled < 13, "a little give past the end: \(pulled)")
        #expect(abs(bar.debugPillInViewport.midX - model.midX) < 0.5, "the model stays on the last tab")
        bar.debugEndPillDrag()
        bar.debugRunPillToRest()
        #expect(abs(drawn(bar).midX - model.midX) < 0.5, "back on the tab")
    }

    @Test func aTapLiftsTheLensWhichFliesAndRestsInFlight() {
        let bar = bar()
        bar.debugLetPillMove(true)
        let start = drawn(bar).midX
        bar.debugSimulateTap(at: 2)
        let target = bar.debugPillInViewport.midX
        #expect(target > start + 100, "guard: the model is on the tapped segment")
        #expect(bar.debugPillIsLifted)
        bar.debugAdvancePill(frames: 1)
        #expect(abs(drawn(bar).midX - start) < 1, "it lifts first and leaves a frame later")

        bar.debugAdvancePill(frames: 24)   // 0.2 s
        #expect(drawn(bar).midX > start + 40, "in flight: \(drawn(bar).midX)")
        bar.debugAdvancePill(frames: 12)   // 0.3 s
        #expect(!bar.debugPillIsLifted, "rested in flight, 0.19 s after the lift")

        bar.debugRunPillToRest()
        #expect(abs(drawn(bar).midX - target) < 0.5)
        #expect(bar.debugPillFill == 1)
        #expect(bar.selectedIndex == 2)
    }

    @Test func aSelectionInCodeSlidesWithoutLifting() {
        let bar = bar()
        bar.debugLetPillMove(true)
        let start = drawn(bar).midX
        bar.select(1)
        #expect(!bar.debugPillIsLifted)
        #expect(bar.debugPillIsMoving)
        bar.debugAdvancePill(frames: 3)
        #expect(drawn(bar).midX > start && drawn(bar).midX < bar.debugPillInViewport.midX, "it slides")
        bar.debugRunPillToRest()
        #expect(abs(drawn(bar).midX - bar.debugPillInViewport.midX) < 0.5)
    }
}

/// The shader compiles at run time (no `.metal` file in the package) — a
/// failure there is silent in the app, the bar just keeps its flat pill, so
/// it is pinned here — and draws the lens where it is told.
@MainActor
struct LiquidLensRendererTests {
    @Test func theShaderCompilesAndDrawsTheLensOnly() async throws {
        let renderer = LiquidLensRenderer.shared
        guard renderer.device != nil else { return }
        await renderer.ready()
        #expect(renderer.isReady, "the shader compiled")

        let target = try #require(renderer.makeTarget(width: 120, height: 60))
        var u = LiquidLensRenderer.Uniforms()
        u.viewWidth = 120; u.viewHeight = 60; u.scale = 1
        u.centreX = 60; u.centreY = 30; u.halfWidth = 40; u.halfHeight = 15
        u.tintR = 1; u.tintG = 1; u.tintB = 1; u.tintA = 1
        u.outline = 1
        u.quadMaxX = 120; u.quadMaxY = 60
        #expect(renderer.render(into: target, uniforms: u, overlay: nil))

        var pixels = [UInt8](repeating: 0, count: 120 * 60 * 4)
        target.getBytes(&pixels, bytesPerRow: 120 * 4, from: MTLRegionMake2D(0, 0, 120, 60), mipmapLevel: 0)
        func pixel(_ x: Int, _ y: Int) -> (b: UInt8, g: UInt8, r: UInt8, a: UInt8) {
            let i = (y * 120 + x) * 4
            return (pixels[i], pixels[i + 1], pixels[i + 2], pixels[i + 3])
        }
        #expect(pixel(60, 30).a == 255 && pixel(60, 30).r > 240, "the fill inside: \(pixel(60, 30))")
        #expect(pixel(2, 2).a == 0, "nothing outside: \(pixel(2, 2))")
        let rim = pixel(60, 15)
        #expect(rim.a > 0 && rim.r < pixel(60, 30).r, "a darker hairline at the rim: \(rim)")
    }
}

/// The lens on the row's line (#1905, the owner's device, 2026-10-30): pulled
/// upward, the host's presentation leans and the lens followed it ~13 pt up,
/// its title with it. The native control keeps both level with the row. And
/// on the row as DRAWN (#2905): the bar's give moves the lens and its title
/// with the other titles.
@MainActor
struct SelectorLensOnTheRowTests {
    /// The lens keeps the presentation's horizontal and size, and the row's
    /// vertical centre, whatever the lean.
    @Test func theLensTakesTheRowsLineAndTheLeansHorizontal() {
        let model = CGRect(x: 100, y: 44, width: 120, height: 40)
        // A lean: scaled about a point above the bar, so shifted up and across.
        let shown = CGRect(x: 104, y: 36, width: 126, height: 42)
        let placed = SelectorLiquidLens.onTheRow(shown: shown, model: model)
        #expect(placed.midY == model.midY, "the lens left the row's line")
        #expect(placed.minX == shown.minX && placed.width == shown.width && placed.height == shown.height)
    }

    /// Its title: at the lens's centre, the shader (one scale, the
    /// horizontal) samples what the presentation maps there, whatever the
    /// two scales.
    @Test(arguments: [(1, 1), (1.04, 1.04), (0.97, 0.97), (1, 1.15), (0.94, 1.2)] as [(CGFloat, CGFloat)])
    func theTitleUnderTheLensIsTheRowsTitle(_ across: CGFloat, _ upright: CGFloat) {
        let lensCentreY: CGFloat = 104
        let mapped = CGRect(x: 3, y: -40, width: 100 * across, height: 100 * upright)
        let origin = SelectorLiquidLens.overlayOriginY(lensCentreY: lensCentreY, mapped: mapped)
        // What the shader samples at the lens's centre (`glass·sx + origin`)
        // against what the presentation maps there (`minY + glass·sy`).
        #expect(abs((lensCentreY * across + origin) - (mapped.minY + lensCentreY * upright)) < 0.001)
    }

    /// Pulled, the bar gives (#2905, the owner's device, 2026-12-13): its
    /// host moves in flight. The lens and its title ride that give together:
    /// the lens's centre is on the row as drawn, and at that centre the
    /// shader samples the title under it. Down, up, with the host's lean (a
    /// scale about a point above the bar), and with the PRESS's stretch,
    /// which UIKit's interactive glass makes taller than wide (traced on the
    /// device: ×1.0–1.1 across, ×1.1–1.2 upright). With one scale for both
    /// axes, the title sat 6–7 pt above the row.
    @Test(arguments: [
        (6, 1, 1), (-6, 1, 1), (6, 1.04, 1.04), (-6, 0.97, 0.97), (0, 1.04, 1.04),
        (0, 1, 1.15), (0, 1, 1.2), (4, 0.94, 1.18),
    ] as [(CGFloat, CGFloat, CGFloat)])
    func pulledTheLensAndItsTitleRideTheRowsGive(_ give: CGFloat, _ across: CGFloat, _ upright: CGFloat) {
        // The model, in the glass's space: the titles' row at y 100–140, its
        // origin 100 down (glass → titles: −100), the lens on the row's line.
        let rowModel = CGRect(x: 0, y: 100, width: 300, height: 40)
        let lensModel = CGRect(x: 10, y: 96, width: 110, height: 48)
        let modelOffsetY = -rowModel.minY
        // The host in flight: scaled about a point above the bar, then moved
        // by the give. Glass y of a titles y, and back.
        let pivot: CGFloat = 40
        func shownY(_ titlesY: CGFloat) -> CGFloat { pivot + upright * (titlesY - modelOffsetY - pivot) + give }
        func titlesY(_ glassY: CGFloat) -> CGFloat { (glassY - give - pivot) / upright + pivot + modelOffsetY }
        func shown(_ rect: CGRect) -> CGRect {
            let top = shownY(rect.minY + modelOffsetY)
            return CGRect(x: rect.minX * across, y: top, width: rect.width * across, height: rect.height * upright)
        }
        // The presentation's glass → titles mapping of (0, 0, 100, 100).
        let top = titlesY(0)
        let mapped = CGRect(x: 0, y: top, width: 100 / across, height: titlesY(100) - top)
        let placed = SelectorLiquidLens.placedOnTheRow(
            lensShown: shown(lensModel), lensModel: lensModel, rowShown: shown(rowModel), rowModel: rowModel,
            mapped: mapped
        )
        // The lens: centred on the row where it is drawn.
        #expect(abs(placed.lens.midY - shown(rowModel).midY) < 0.001, "the lens left the row's line")
        // Its title: what the shader samples at the lens's centre is the
        // row's line in the titles.
        let sampled = placed.lens.midY * (mapped.width / 100) + placed.overlayOriginY
        #expect(abs(sampled - (rowModel.midY + modelOffsetY)) < 0.001, "the title is off the row's line")
    }
}
