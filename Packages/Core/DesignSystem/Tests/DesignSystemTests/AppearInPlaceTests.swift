import Testing
import UIKit
@testable import DesignSystem

/// A BUTTON COMES IN WHERE IT WILL STAND (the owner's device, 2026-12-12): a
/// text page's "Follow back", in a stack pinned by its trailing edge beside
/// the "…", slid in from the "…" while the stack grew to the left to take
/// it; the media page's, after the name, bounced in place. The appear is a
/// scale and a fade from the button's own frame, wherever its host is pinned.
@MainActor
@Suite(.serialized)
struct AppearInPlaceTests {
    /// A window whose clock stands still, so the presentation is read at
    /// chosen points of the appear.
    private func frozenWindow() -> UIWindow {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.isHidden = false
        window.layer.speed = 0
        window.layer.timeOffset = 0
        return window
    }

    /// `[button][•••]` in a row, the stack pinned by `edge` in a 360 pt host.
    private func row(
        in window: UIWindow, pinnedBy edge: NSLayoutConstraint.Attribute, reduced: Bool
    ) -> (button: AppButton, host: UIView) {
        let host = UIView(frame: CGRect(x: 15, y: 100, width: 360, height: 44))
        window.addSubview(host)
        let button = AppButton(aspect: .rowAction, size: .row, content: .title("Follow back"))
        button.reducesMotion = { reduced }
        let menu = UIView()
        menu.translatesAutoresizingMaskIntoConstraints = false
        let stack = UIStackView(arrangedSubviews: [button, menu])
        stack.axis = .horizontal
        stack.alignment = .top
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(stack)
        let pin = edge == .trailing
            ? stack.trailingAnchor.constraint(equalTo: host.trailingAnchor)
            : stack.leadingAnchor.constraint(equalTo: host.leadingAnchor)
        NSLayoutConstraint.activate([
            pin, stack.topAnchor.constraint(equalTo: host.topAnchor),
            menu.widthAnchor.constraint(equalToConstant: 30), menu.heightAnchor.constraint(equalToConstant: 30),
        ])
        button.isHidden = true
        host.layoutIfNeeded()
        return (button, host)
    }

    /// Where `view`'s centre is SEEN in `ancestor`: every level read from its
    /// presentation (its position and bounds), the view's own scale aside.
    private func seenCenter(of view: UIView, in ancestor: UIView) -> CGPoint {
        var point = (view.layer.presentation() ?? view.layer).position
        var layer = view.layer.superlayer
        while let current = layer, current !== ancestor.layer {
            let shown = current.presentation() ?? current
            let bounds = shown.bounds
            point.x += shown.position.x - bounds.minX - shown.anchorPoint.x * bounds.width
            point.y += shown.position.y - bounds.minY - shown.anchorPoint.y * bounds.height
            layer = current.superlayer
        }
        return point
    }

    @Test(arguments: [
        (NSLayoutConstraint.Attribute.trailing, false), (.trailing, true), (.leading, false), (.leading, true),
    ])
    func theButtonStandsWhereItWillStandThroughoutItsAppear(
        _ edge: NSLayoutConstraint.Attribute, _ reduced: Bool
    ) throws {
        let window = frozenWindow()
        defer { window.isHidden = true }
        let (button, host) = row(in: window, pinnedBy: edge, reduced: reduced)

        button.appear(animated: true)
        CATransaction.flush()
        let final = button.convert(CGPoint(x: button.bounds.midX, y: button.bounds.midY), to: host)

        #expect(button.events.last == (reduced ? .fadeIn : .bounceIn))
        let start = try #require(button.layer.presentation(), "no presentation to read")
        #expect(start.opacity < 0.1, "it fades in")
        for time in [0, 0.03, 0.08, 0.15, 0.3] as [CFTimeInterval] {
            window.layer.timeOffset = time
            CATransaction.flush()
            let seen = seenCenter(of: button, in: host)
            #expect(abs(seen.x - final.x) < 0.5, "at \(time) s: x \(seen.x), not where it stands (\(final.x))")
            #expect(abs(seen.y - final.y) < 0.5, "at \(time) s: y \(seen.y), not where it stands (\(final.y))")
        }
    }

    /// The shift is the neighbours' midline move, less the host's own move.
    @Test func theShiftTakesTheHostsMoveBackOff() {
        let shift = AppControl.hostShift(midline: CGPoint(x: 0, y: 3), hostMove: CGPoint(x: -88, y: 0))
        #expect(shift == CGPoint(x: 88, y: 3))
        #expect(AppControl.hostShift(midline: .zero, hostMove: .zero) == .zero)
    }
}
