import Testing
import UIKit
@testable import DesignSystem

/// The back button's chevron is the owner's (#2693): on a bar whose screen
/// sets its own appearance, and in the system's place, so nothing beside it
/// moves.
@MainActor
struct BackIndicatorStyleTests {
    private func imageViews(in view: UIView) -> [UIImageView] {
        view.subviews.flatMap { sub in ((sub as? UIImageView).map { [$0] } ?? []) + imageViews(in: sub) }
    }

    /// A stack of two screens in a window, the top one setting `appearance`
    /// as its own (or none): its bar, laid out.
    private func pushed(appearance: UINavigationBarAppearance?, legacy: UIImage? = nil) -> (UIWindow, UINavigationBar) {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let nav = ChevronBackNavigationController(rootViewController: UIViewController())
        nav.navigationBar.backIndicatorImage = legacy
        nav.navigationBar.backIndicatorTransitionMaskImage = legacy
        nav.navigationBar.tintColor = .black
        window.rootViewController = nav
        window.makeKeyAndVisible()
        let top = UIViewController()
        top.view.backgroundColor = .white
        if let appearance {
            top.navigationItem.standardAppearance = appearance
            top.navigationItem.scrollEdgeAppearance = appearance
        }
        nav.pushViewController(top, animated: false)
        nav.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        return (window, nav.navigationBar)
    }

    private func drawsOwnersChevron(_ bar: UINavigationBar) -> Bool {
        imageViews(in: bar).contains { String(describing: $0.image).contains("core.chevron.left") }
    }

    @Test func aScreensOwnAppearanceKeepsTheOwnersChevron() {
        let appearance = BackIndicatorStyle.barAppearance()
        appearance.configureWithTransparentBackground()
        let (window, bar) = pushed(appearance: appearance)
        defer { window.isHidden = true }
        #expect(drawsOwnersChevron(bar))
    }

    @Test func aBarWithNoAppearanceTakesTheDefault() {
        let (window, bar) = pushed(appearance: nil, legacy: BackIndicatorStyle.chevron)
        defer { window.isHidden = true }
        #expect(drawsOwnersChevron(bar))
    }

    /// The back button's chevron: the image view inside the bar's button
    /// (the other one is the title's transition mask).
    private func indicator(_ bar: UINavigationBar) throws -> UIImageView {
        func inButton(_ view: UIView) -> Bool {
            var v = view.superview
            while let s = v, s !== bar {
                if String(describing: type(of: s)).contains("Button") { return true }
                v = s.superview
            }
            return false
        }
        let chevrons = imageViews(in: bar).filter { view in
            let name = String(describing: view.image)
            return name.contains("chevron") && !name.contains("Mask")
        }
        print("[back-indicator] chevrons \(chevrons.map { "\(String(describing: $0.image).prefix(90)) \($0.convert($0.bounds, to: nil)) button=\(inButton($0))" })")
        // Ours is set as the transition mask too: the shown one is the
        // larger, the button scaling its indicator as it does the system's.
        let shown = chevrons.filter(inButton).max { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }
        return try #require(shown, "no back chevron in the bar")
    }

    /// The view drawn alone at 3×.
    private func drawn(_ view: UIView) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = false
        return UIGraphicsImageRenderer(size: view.bounds.size, format: format).image { context in
            view.layer.render(in: context.cgContext)
        }
    }

    /// The box of the chevron's ink, in window points: the image view drawn
    /// alone (the bar's glass is not drawn by a layer render), its inked
    /// pixels found and mapped to the window.
    private func inkBox(_ bar: UINavigationBar) throws -> CGRect {
        let view = try indicator(bar)
        let scale: CGFloat = 3
        let cg = try #require(drawn(view).cgImage)
        let w = cg.width, h = cg.height
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = try #require(CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                         space: CGColorSpaceCreateDeviceRGB(),
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h { for x in 0..<w where pixels[(y * w + x) * 4 + 3] > 127 {
            minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
        } }
        try #require(maxX >= 0, "the chevron draws no ink")
        let local = CGRect(x: CGFloat(minX) / scale, y: CGFloat(minY) / scale,
                           width: CGFloat(maxX - minX + 1) / scale, height: CGFloat(maxY - minY + 1) / scale)
        return view.convert(local, to: nil)
    }

    /// The board's overlay (`dev/symbols/family/previews`): the system's
    /// chevron in red under the owner's, where the bar lays each, on a light
    /// and a dark ground, written where the run asks.
    private func writeOverlay(system: (UIImage, CGRect), owner: (UIImage, CGRect)) {
        let area = system.1.union(owner.1).insetBy(dx: -12, dy: -8)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 8
        let size = CGSize(width: area.width * 2, height: area.height)
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            for (index, ground, ink) in [(0, UIColor.white, UIColor.black), (1, UIColor.black, UIColor.white)] {
                let dx = CGFloat(index) * area.width - area.minX, dy = -area.minY
                ground.setFill()
                context.fill(CGRect(x: CGFloat(index) * area.width, y: 0, width: area.width, height: area.height))
                system.0.withTintColor(.systemRed.withAlphaComponent(0.7)).draw(in: system.1.offsetBy(dx: dx, dy: dy))
                owner.0.withTintColor(ink.withAlphaComponent(0.7)).draw(in: owner.1.offsetBy(dx: dx, dy: dy))
            }
        }
        // Only when a run asks for it: `TEST_RUNNER_BOARD_DIR=<dir> xcodebuild test …`.
        guard let dir = ProcessInfo.processInfo.environment["BOARD_DIR"] else { return }
        let url = URL(fileURLWithPath: dir).appendingPathComponent("part3-back-overlay.png")
        try? image.pngData()?.write(to: url)
        print("[back-indicator] overlay \(url.path)")
    }

    @Test func theOwnersChevronSitsInTheSystemsPlace() throws {
        let (systemWindow, systemBar) = pushed(appearance: nil)
        let system = try inkBox(systemBar)
        let systemView = try indicator(systemBar)
        let systemShot = (drawn(systemView), systemView.convert(systemView.bounds, to: nil))
        systemWindow.isHidden = true
        let (window, bar) = pushed(appearance: nil, legacy: BackIndicatorStyle.chevron)
        let owner = try inkBox(bar)
        let ownerView = try indicator(bar)
        let ownerShot = (drawn(ownerView), ownerView.convert(ownerView.bounds, to: nil))
        window.isHidden = true
        writeOverlay(system: systemShot, owner: ownerShot)
        print("[back-indicator] system \(system) owner \(owner)")
        #expect(abs(owner.height - system.height) <= 0.5, "the owner's chevron is \(owner.height) tall, the system's \(system.height)")
        #expect(abs(owner.midY - system.midY) <= 0.5, "the owner's chevron centres at \(owner.midY), the system's at \(system.midY)")
        #expect(abs(owner.minX - system.minX) <= 0.5, "the owner's chevron starts at \(owner.minX), the system's at \(system.minX)")
    }
}
