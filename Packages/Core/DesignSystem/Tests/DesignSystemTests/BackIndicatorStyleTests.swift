import Testing
import UIKit
@testable import DesignSystem

/// The back button's chevron is the owner's (#2693): on a bar whose screen
/// sets its own appearance, and centred for the eye in its bubble (#3165).
@MainActor
struct BackIndicatorStyleTests {
    private func imageViews(in view: UIView) -> [UIImageView] {
        view.subviews.flatMap { sub in ((sub as? UIImageView).map { [$0] } ?? []) + imageViews(in: sub) }
    }

    /// A stack of two screens in a window, the top one setting `appearance`
    /// as its own (or none): its bar, laid out.
    private func pushed(
        appearance: UINavigationBarAppearance?, legacy: UIImage? = nil,
        direction: UIUserInterfaceLayoutDirection = .leftToRight, back: UIBarButtonItem? = nil
    ) -> (UIWindow, UINavigationBar) {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let nav = ChevronBackNavigationController(rootViewController: UIViewController())
        nav.navigationBar.backIndicatorImage = legacy
        nav.navigationBar.backIndicatorTransitionMaskImage = legacy
        nav.navigationBar.tintColor = .black
        let semantic: UISemanticContentAttribute = direction == .rightToLeft ? .forceRightToLeft : .forceLeftToRight
        [window, nav.view, nav.navigationBar].forEach { $0?.semanticContentAttribute = semantic }
        window.traitOverrides.layoutDirection = direction == .rightToLeft ? .rightToLeft : .leftToRight
        window.rootViewController = nav
        window.makeKeyAndVisible()
        let top = UIViewController()
        top.view.backgroundColor = .white
        if let appearance {
            top.navigationItem.standardAppearance = appearance
            top.navigationItem.scrollEdgeAppearance = appearance
        }
        top.navigationItem.leftBarButtonItem = back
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
        let (window, bar) = pushed(appearance: nil, legacy: BackIndicatorStyle.chevron())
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

    /// The bubble the bar draws round the back button.
    private func bubble(of view: UIView) throws -> CGRect {
        var up: UIView? = view
        while let next = up, !String(describing: type(of: next)).contains("UIButtonBarButton") { up = next.superview }
        let found = try #require(up, "no bubble round the chevron")
        return found.convert(found.bounds, to: nil)
    }

    /// Its middle on the bubble's for the eye: the outline 0.8 pt before it
    /// (after it, right to left), and level with it.
    @Test(arguments: [UIUserInterfaceLayoutDirection.leftToRight, .rightToLeft])
    func theOwnersChevronIsCentredForTheEyeInItsBubble(_ direction: UIUserInterfaceLayoutDirection) throws {
        let (window, bar) = pushed(appearance: nil, legacy: BackIndicatorStyle.chevron(in: direction), direction: direction)
        defer { window.isHidden = true }
        let ink = try inkBox(bar), bubble = try bubble(of: indicator(bar))
        let lean = OpticalCentre.lean(of: direction == .rightToLeft ? .chevronRight : .chevronLeft)
        // The button draws the 16 pt chevron at its large scale, about 20 pt.
        let eye = CGPoint(x: ink.midX + lean.horizontal * 20, y: ink.midY + lean.vertical * 20)
        print("[back-indicator] \(direction == .rightToLeft ? "rtl" : "ltr") ink \(ink) bubble \(bubble) eye \(eye)")
        #expect(abs(eye.x - bubble.midX) <= 0.5, "across: the eye's middle at \(eye.x), the bubble's \(bubble.midX)")
        #expect(abs(eye.y - bubble.midY) <= 0.5, "down: the eye's middle at \(eye.y), the bubble's \(bubble.midY)")
        #expect((ink.midX < bubble.midX) == (direction == .leftToRight), "moved the wrong way: \(ink.midX) in \(bubble.midX)")
    }

    /// As tall as the system's, so the bar beside it is the system's.
    @Test func theOwnersChevronIsAsTallAsTheSystems() throws {
        let (systemWindow, systemBar) = pushed(appearance: nil)
        let system = try inkBox(systemBar)
        systemWindow.isHidden = true
        let (window, bar) = pushed(appearance: nil, legacy: BackIndicatorStyle.chevron())
        let owner = try inkBox(bar)
        window.isHidden = true
        #expect(abs(owner.height - system.height) <= 0.5, "the owner's chevron is \(owner.height) tall, the system's \(system.height)")
    }

    /// A back button that is a plain item (the feed's, over media) draws the
    /// chevron where UIKit's own does: a push from one to the other moves
    /// nothing.
    @Test func aPlainBackItemStandsWhereUIKitsDoes() throws {
        let (window, bar) = pushed(appearance: nil, legacy: BackIndicatorStyle.chevron())
        let own = try inkBox(bar), ownBubble = try bubble(of: indicator(bar))
        window.isHidden = true
        let (plainWindow, plainBar) = pushed(appearance: nil, legacy: nil, back: BarItems.icon(id: "back", image: AppSymbol.back(in: .leftToRight).image(), label: "Back") {})
        defer { plainWindow.isHidden = true }
        let plain = try inkBox(plainBar), plainBubble = try bubble(of: indicator(plainBar))
        print("[back-indicator] own \(own) in \(ownBubble), plain \(plain) in \(plainBubble)")
        #expect(abs((own.midX - ownBubble.midX) - (plain.midX - plainBubble.midX)) <= 0.5)
        #expect(abs((own.midY - ownBubble.midY) - (plain.midY - plainBubble.midY)) <= 0.5)
    }
}
