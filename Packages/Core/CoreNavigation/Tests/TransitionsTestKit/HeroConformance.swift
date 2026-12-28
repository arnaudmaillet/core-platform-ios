import QuartzCore
import TestSupport
import Transitions
import UIKit

/// The rules every hero adopter keeps, checked by flying it (#3016).
///
/// ⚠️ TEST TARGETS ONLY. The kit drives the production legs through
/// `@testable import Transitions`, so it does not build in Release, and no app
/// target may link it (`TargetParityGuardTests`).
///
/// It reads what the VIEWS draw, on the model: a test host composites no
/// video, so "has drawn" is said by the fixture and an undrawn surface is a
/// hole. It proves the hand-offs' decisions, not that the render server kept
/// up: that stays a device check.
public enum HeroRule: String, CaseIterable, Sendable {
    /// At take-off, while the source still shows, no opaque ground of the card
    /// or of its page window covers it under a surface that has not drawn.
    case takeOffShowsThePicture
    /// The card stays over the landing until the source's own picture is on
    /// screen, or to the hold's ceiling.
    case landingWaitsForThePicture
    /// The hold keeps the landing it asks alive, when only the closing
    /// session did.
    case landingOutlivesTheSession
    /// Nothing on the landing is still fading in once the card has left.
    case nothingFadesAfterTheCard
    /// A surface that stops drawing gives the card its cover back, on the
    /// present, the tap back and the grab.
    case aStallBringsTheCoverBack
    /// Every way a present ends settles the first-frame gate: landed, the
    /// source is hidden and the ground opaque; taken back, the source stays.
    case everyPresentSettlesTheGate
}

/// How the hero was driven.
public enum HeroLeg: String, CaseIterable, Sendable { case present, tapBack, grab }

/// One broken rule, on one leg.
public struct HeroViolation: Hashable, Sendable, CustomStringConvertible {
    public let rule: HeroRule
    public let leg: HeroLeg
    /// The page frames its picture in a window (`zoomPageFraming`), or fills.
    public let framed: Bool
    public let detail: String

    public var description: String {
        "\(rule.rawValue), \(leg.rawValue), \(framed ? "framed" : "full") page: \(detail)"
    }
}

/// The CORE's own breaks of the rules, seen by the kit and left as they are
/// until their fix is decided (#3016, second batch). A test states which of
/// them its adopter meets, so the fix shows up as a test to change.
public enum HeroKnownGap: String, CaseIterable, Sendable {
    /// Only the grab tells the card its surface stopped drawing
    /// (`zoomLiveMediaDidStall`): a present onto a full page hides the source
    /// at the gate's ceiling and leaves a hole.
    case stallOnPresent
    /// The same on the tap back: the page is hidden over a hole.
    case stallOnTapBack
    /// A present that lands before its first-frame gate hides the source but
    /// never tells the card (`zoomSourceShowsUnderCard(false)`): the page
    /// window stays clear, as the cover over the page.
    case landingBeforeTheGate

    func covers(_ violation: HeroViolation) -> Bool {
        switch self {
        case .stallOnPresent:
            violation.rule == .aStallBringsTheCoverBack && violation.leg == .present && !violation.framed
        case .stallOnTapBack:
            violation.rule == .aStallBringsTheCoverBack && violation.leg == .tapBack && !violation.framed
        case .landingBeforeTheGate:
            violation.rule == .everyPresentSettlesTheGate && violation.framed
                && violation.detail.hasPrefix(HeroConformance.landedOnAClearGround)
        }
    }
}

/// What a check found.
public struct HeroReport: Sendable {
    /// Breaks that no known gap explains: the adopter's, or a new one of the
    /// core's. A conforming adopter has none.
    public internal(set) var violations: Set<HeroViolation> = []
    /// The core's known gaps this adopter meets.
    public internal(set) var knownGaps: Set<HeroKnownGap> = []
    /// The rules this adopter gives nothing to check on (no live media, a
    /// landing always ready, no view of its own).
    public internal(set) var skipped: Set<HeroRule> = []

    mutating func found(_ violation: HeroViolation) {
        if let gap = HeroKnownGap.allCases.first(where: { $0.covers(violation) }) {
            knownGaps.insert(gap)
        } else {
            violations.insert(violation)
        }
    }

    mutating func merge(_ other: HeroReport) {
        violations.formUnion(other.violations)
        knownGaps.formUnion(other.knownGaps)
        skipped.formUnion(other.skipped)
    }
}

@MainActor
public enum HeroConformance {
    nonisolated static let landedOnAClearGround = "landed before the gate, on a clear ground"
    static let noFlight = "the leg staged no flight"

    /// Every rule, on every leg and both page shapes.
    public static func check(_ adopter: HeroAdopterFixture) async -> HeroReport {
        var report = HeroReport()
        for rule in HeroRule.allCases { report.merge(await check(rule, of: adopter)) }
        return report
    }

    /// One rule.
    public static func check(_ rule: HeroRule, of adopter: HeroAdopterFixture) async -> HeroReport {
        var report = HeroReport()
        for framed in [false, true] {
            switch rule {
            case .takeOffShowsThePicture:
                await checkTakeOff(adopter, framed: framed, into: &report)
            case .landingWaitsForThePicture:
                await checkLanding(adopter, rule: rule, framed: framed, into: &report)
            case .landingOutlivesTheSession:
                await checkLanding(adopter, rule: rule, framed: framed, into: &report)
            case .nothingFadesAfterTheCard:
                await checkFades(adopter, framed: framed, into: &report)
            case .aStallBringsTheCoverBack:
                await checkStall(adopter, framed: framed, into: &report)
            case .everyPresentSettlesTheGate:
                await checkGate(adopter, framed: framed, into: &report)
            }
        }
        return report
    }

    // MARK: - Take-off

    private static func checkTakeOff(
        _ adopter: HeroAdopterFixture, framed: Bool, into report: inout HeroReport
    ) async {
        await onStage(adopter, framed: framed, opensLive: adopter.opensLive) { stage in
            func broke(_ detail: String) {
                report.found(HeroViolation(
                    rule: .takeOffShowsThePicture, leg: .present, framed: framed, detail: detail
                ))
            }
            guard let leg = stage.stagePresent() else { return broke(noFlight) }
            defer { leg.finish(at: .start) }
            guard !stage.log.isHidden else { return broke("the source was hidden before the card was committed") }
            let seen = stage.colour(at: stage.sourcePoint)
            if !seen.matches(adopter.picture), !seen.matches(HeroStage.twinColour) {
                broke("\(seen) over the source, neither its picture nor the card's")
            }
        }
    }

    // MARK: - The landing's hold

    private static func checkLanding(
        _ adopter: HeroAdopterFixture, rule: HeroRule, framed: Bool, into report: inout HeroReport
    ) async {
        guard adopter.landingWaits else {
            report.skipped.insert(rule)
            return
        }
        for leg in [HeroLeg.tapBack, .grab] {
            func broke(_ detail: String) {
                report.found(HeroViolation(rule: rule, leg: leg, framed: framed, detail: detail))
            }
            // The picture never comes: the card stays, and only the ceiling
            // ends the hold.
            await onStage(adopter, framed: framed) { stage in
                // The session's things outlive it here, unless that is the
                // rule: then they go as the pop lands.
                let kept = rule == .landingWaitsForThePicture ? stage.ownedBySession : []
                guard await close(stage, adopter, by: leg) else { return broke(noFlight) }
                var lostTheSource = false
                await settle {
                    if stage.log.cardIsUp, stage.log.source == nil { lostTheSource = true }
                    return !stage.log.cardIsUp
                }
                if stage.log.cardIsUp { broke("the card never left") }
                if lostTheSource { broke("the source went while the card was over it") }
                if stage.log.landingAnswers.contains(true) {
                    broke("the source said ready with nothing on screen")
                }
                withExtendedLifetime(kept) {}
            }
            guard rule == .landingWaitsForThePicture else { continue }
            // The picture is there: the card goes on the source's word.
            await onStage(adopter, framed: framed) { stage in
                stage.landingIsShown = true
                guard await close(stage, adopter, by: leg) else { return broke(noFlight) }
                await settle { !stage.log.cardIsUp }
                if stage.log.landingAnswers.last != true {
                    broke("the picture was on screen and the source never said so")
                }
            }
        }
    }

    // MARK: - After the card

    private static func checkFades(
        _ adopter: HeroAdopterFixture, framed: Bool, into report: inout HeroReport
    ) async {
        guard adopter.landingWaits, let landingView = adopter.landingView else {
            report.skipped.insert(.nothingFadesAfterTheCard)
            return
        }
        for leg in [HeroLeg.tapBack, .grab] {
            func broke(_ detail: String) {
                report.found(HeroViolation(
                    rule: .nothingFadesAfterTheCard, leg: leg, framed: framed, detail: detail
                ))
            }
            await onStage(adopter, framed: framed) { stage in
                guard await close(stage, adopter, by: leg) else { return broke(noFlight) }
                // Mid-hold, the landing's picture arrives.
                await settle { stage.log.landingAnswers.count > 1 || !stage.log.cardIsUp }
                stage.landingIsShown = true
                var fade: String?
                await settle {
                    guard !stage.log.cardIsUp else { return false }
                    fade = landingView(stage).flatMap { runningFade(in: $0.layer) }
                    return true
                }
                // And for a few looks after it.
                for _ in 0..<12 where fade == nil {
                    await settle(looks: 1) { false }
                    fade = landingView(stage).flatMap { runningFade(in: $0.layer) }
                }
                if let fade { broke("the landing was still fading once the card had left (\(fade))") }
            }
        }
    }

    /// The first fade still visible at or under `layer`: an opacity animation, or a
    /// cross-fade transition.
    private static func runningFade(in layer: CALayer) -> String? {
        for key in layer.animationKeys() ?? [] {
            let animation = layer.animation(forKey: key)
            if animation is CATransition { return "\(type(of: layer)) \(key)" }
            // A fade over its last hundredths has nothing left to show.
            guard (animation as? CAPropertyAnimation)?.keyPath == "opacity",
                  let drawn = layer.presentation() else { continue }
            if abs(drawn.opacity - layer.opacity) > 0.02 { return "\(type(of: layer)) \(key)" }
        }
        for sublayer in layer.sublayers ?? [] {
            if let fade = runningFade(in: sublayer) { return fade }
        }
        return nil
    }

    // MARK: - A stall

    private static func checkStall(
        _ adopter: HeroAdopterFixture, framed: Bool, into report: inout HeroReport
    ) async {
        guard adopter.makeSurface != nil else {
            report.skipped.insert(.aStallBringsTheCoverBack)
            return
        }
        for leg in HeroLeg.allCases where leg != .present || adopter.opensLive {
            await onStage(adopter, framed: framed, opensLive: leg == .present) { stage in
                func broke(_ detail: String) {
                    report.found(HeroViolation(
                        rule: .aStallBringsTheCoverBack, leg: leg, framed: framed, detail: detail
                    ))
                }
                // Staged and held where the gate waits: the surface it took
                // has a frame and never draws it, so the gate times out.
                var point = stage.sourcePoint
                var staged: HeroStagedLeg?
                var grab: HeroStagedGrab?
                switch leg {
                case .present:
                    staged = stage.stagePresent()
                case .tapBack, .grab:
                    guard stage.open(), let surface = adopter.makeSurface?() else { return broke(noFlight) }
                    surface.setDrawn(false)
                    stage.page.flying = surface.view
                    point = stage.pagePoint
                    if leg == .grab { grab = stage.stageGrab() } else { staged = stage.stageTapBack() }
                }
                await settle { leg == .present ? stage.log.isHidden : stage.page.contentIsHidden }
                let seen = stage.colour(at: point)
                if !seen.matches(adopter.picture) { broke("\(seen) where the cover belongs") }
                staged?.finish(at: .start)
                await grab?.abandon()
            }
        }
    }

    // MARK: - The present's ends

    private static func checkGate(
        _ adopter: HeroAdopterFixture, framed: Bool, into report: inout HeroReport
    ) async {
        func broke(_ detail: String) {
            report.found(HeroViolation(
                rule: .everyPresentSettlesTheGate, leg: .present, framed: framed, detail: detail
            ))
        }
        // A full page has only the dim behind the card, so a card flying a
        // drawn surface is right to stay clear there (`applyContentFloor`).
        let groundIsOwed = framed || !adopter.opensLive

        // The gate runs: the surface has drawn.
        await onStage(adopter, framed: framed, opensLive: adopter.opensLive, drawn: true) { stage in
            guard let leg = stage.stagePresent() else { return broke(noFlight) }
            defer { leg.finish(at: .start) }
            guard await settle(until: { stage.log.isHidden }) else { return broke("the gate never hid the source") }
            let seen = stage.colour(at: stage.sourcePoint)
            if groundIsOwed, !seen.matches(adopter.picture) { broke("the gate closed on a clear ground: \(seen)") }
        }
        // The flight lands first, in the turn it was staged.
        await onStage(adopter, framed: framed, opensLive: adopter.opensLive) { stage in
            stage.page.isRendering = false
            guard let leg = stage.stagePresent() else { return broke(noFlight) }
            leg.finish(at: .end)
            if !stage.log.isHidden { broke("landed before the gate, the source still showing") }
            let seen = stage.colour(at: stage.pagePoint)
            if groundIsOwed, !seen.matches(adopter.picture) { broke("\(landedOnAClearGround): \(seen)") }
            stage.page.isRendering = true
        }
        // Taken back first: a late gate must not hide a source that stays.
        await onStage(adopter, framed: framed, opensLive: adopter.opensLive) { stage in
            guard let leg = stage.stagePresent() else { return broke(noFlight) }
            leg.finish(at: .start)
            // Well past the gate's ceiling, in looks.
            let wasHidden = await settle(looks: 40) { stage.log.isHidden }
            if wasHidden { broke("taken back, and the late gate hid the source") }
            if stage.log.cardIsUp { broke("taken back, and the card stayed") }
        }
    }

    // MARK: - The stage

    private static func onStage(
        _ adopter: HeroAdopterFixture, framed: Bool, opensLive: Bool = false, drawn: Bool = false,
        _ body: (HeroStage) async -> Void
    ) async {
        let stage = HeroStage(framed: framed)
        defer { stage.takeDown() }
        if opensLive, let surface = adopter.makeSurface?() {
            surface.setDrawn(drawn)
            stage.departingSurface = surface.view
        }
        stage.adopt(await adopter.makeSource(stage))
        await body(stage)
    }

    /// Opens the page, then closes it by `leg` to the landing. Nothing of the
    /// legs is kept: only the hold holds the source from here. The card flies
    /// home on a surface that draws, if it can fly one; from the landing it
    /// draws when the landing does (`HeroStage.landingIsShown`).
    private static func close(_ stage: HeroStage, _ adopter: HeroAdopterFixture, by leg: HeroLeg) async -> Bool {
        guard stage.open() else { return false }
        if let surface = adopter.makeSurface?() {
            surface.setDrawn(true)
            stage.returningSurface = surface
            stage.page.flying = surface.view
        }
        if leg == .grab { return await stage.stageGrab().commit() }
        guard let back = stage.stageTapBack() else { return false }
        back.finish(at: .end)
        return back.context.completed == true
    }
}
