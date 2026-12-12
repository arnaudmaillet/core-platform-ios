import DesignSystem
import Testing
import UIKit
@testable import CoreNavigation

/// UIKit's two back swipes on the swipe contract (#2842, design doc 0018):
/// the old gates against the new, over every input `NativePopPolicy` reads.
/// Pure: the real gestures need a finger, which the simulator does not take.
struct NativePopGateTests {
    /// One combination of the policy's inputs.
    private struct Inputs: CustomStringConvertible {
        var isAtRoot: Bool
        var isTransitioning: Bool
        var hidesBackButton: Bool
        var owns: Bool?
        var customLeading: Bool
        var supplements: Bool
        var declared: ScreenLeaving?

        var description: String {
            "root \(isAtRoot) moving \(isTransitioning) hidden \(hidesBackButton) owns \(String(describing: owns)) "
                + "custom \(customLeading) supplements \(supplements) declared \(String(describing: declared))"
        }

        /// The enabler's decision before #2842.
        var oldEdgePop: Bool {
            NativePopPolicy.shouldBegin(
                isAtRoot: isAtRoot, isTransitioning: isTransitioning, hidesBackButton: hidesBackButton,
                ownsInteractiveDismissal: owns, hasCustomLeadingItem: customLeading,
                leadingItemsSupplementBackButton: supplements, declaredLeaving: declared
            )
        }

        func context(rootPlace: SwipeContext.Place = .tabRoot) -> SwipeContext {
            NativePopGate.context(isAtRoot: isAtRoot, rootPlace: rootPlace) {
                NativePopPolicy.backAnswer(
                    isTransitioning: isTransitioning, hidesBackButton: hidesBackButton,
                    ownsInteractiveDismissal: owns, hasCustomLeadingItem: customLeading,
                    leadingItemsSupplementBackButton: supplements, declaredLeaving: declared
                )
            }
        }
    }

    /// Every combination: 2 × 2 × 2 × 3 × 2 × 2 × 4 = 384.
    private static let sweep: [Inputs] = {
        var all: [Inputs] = []
        let flags = [false, true]
        for root in flags {
            for moving in flags {
                for hidden in flags {
                    for owns in [nil, false, true] as [Bool?] {
                        for custom in flags {
                            for supplements in flags {
                                for declared in [nil, .nativeBack, .ownGesture, .controlsOnly] as [ScreenLeaving?] {
                                    all.append(Inputs(
                                        isAtRoot: root, isTransitioning: moving, hidesBackButton: hidden, owns: owns,
                                        customLeading: custom, supplements: supplements, declared: declared
                                    ))
                                }
                            }
                        }
                    }
                }
            }
        }
        return all
    }()

    @Test func theEdgePopBeginsExactlyAsBefore() {
        #expect(Self.sweep.count == 384)
        for inputs in Self.sweep {
            #expect(NativePopGate.edgePopBegins(screen: SwipeTable(), context: inputs.context()) == inputs.oldEdgePop,
                    "\(inputs)")
            #expect(NativePopGate.edgePopBegins(screen: SwipeTable(), context: inputs.context(rootPlace: .drawer))
                == inputs.oldEdgePop, "the drawer's stack keeps the same policy: \(inputs)")
        }
    }

    /// Before: the edge's policy, then the screen's `ContentPopGating`. Now:
    /// the gate stands for the content under the finger, and the stack's
    /// back answers the rest.
    @Test func theContentPopBeginsExactlyAsBefore() {
        for inputs in Self.sweep {
            for gateAllows in [false, true] {
                let begins = NativePopGate.contentPopBegins(screen: SwipeTable(), context: inputs.context()) {
                    gateAllows
                }
                #expect(begins == (inputs.oldEdgePop && gateAllows), "gate \(gateAllows), \(inputs)")
            }
        }
    }

    /// The table is read: a block on the interior keeps the full-surface pop
    /// (a pushed profile in select mode), never the edge's fixed rule F1.
    @Test func aBlockedInteriorHoldsOnlyTheFullSurfacePop() {
        let pushed = SwipeContext(place: .pushed, back: .available(.native))
        let held = SwipeAnswer.block(reason: "select mode")
        let selecting = SwipeTable([.leftward: held, .rightward: held])
        #expect(!NativePopGate.contentPopBegins(screen: selecting, context: pushed) { true })
        #expect(NativePopGate.edgePopBegins(screen: selecting, context: pushed), "F1: the edge is back")
    }

    /// The gate is not asked when back is not UIKit's (a screen may measure
    /// its content to answer).
    @Test func theScreensGateIsAskedOnlyWhenUIKitCarriesBack() {
        var asked = 0
        let own = SwipeContext(place: .pushed, back: .available(.own))
        #expect(!NativePopGate.contentPopBegins(screen: SwipeTable(), context: own) {
            asked += 1
            return true
        })
        #expect(asked == 0)
    }

    /// Who carries a pushed screen's back, and why it is held.
    @Test func aPushedScreensBackNamesItsCarrier() {
        func back(
            moving: Bool = false, hidden: Bool = false, owns: Bool? = nil, custom: Bool = false,
            declared: ScreenLeaving? = nil
        ) -> SwipeContext.BackAnswer {
            NativePopPolicy.backAnswer(
                isTransitioning: moving, hidesBackButton: hidden, ownsInteractiveDismissal: owns,
                hasCustomLeadingItem: custom, leadingItemsSupplementBackButton: false, declaredLeaving: declared
            )
        }
        #expect(back() == .available(.native))
        #expect(back(declared: .ownGesture) == .available(.own), "the hero or the slide closes it")
        #expect(back(owns: true) == .available(.own))
        #expect(back(declared: .controlsOnly) == .held(reason: "left by its controls only"))
        #expect(back(moving: true) == .held(reason: "mid-transition"))
        #expect(back(hidden: true, declared: .ownGesture) == .held(reason: "back button hidden"))
        #expect(back(custom: true) == .held(reason: "a custom leading item replaces back"))
    }
}
