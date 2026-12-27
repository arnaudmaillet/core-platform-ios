import Testing
import UIKit
@testable import DesignSystem

/// An animated icon on the app's button (#3179): drawn over the glyph, which
/// comes back as it was; the button's state never waits.
@MainActor
struct AnimatedButtonIconTests {
    private let clock = AnimatedIconTests.HandClock()
    private let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 200, height: 200))

    private func heart() -> AppIconButton {
        let button = AppIconButton(style: .glyph, content: .init(symbol: AppSymbol.like.rawValue, count: 12))
        button.selectedTint = Palette.likesPink
        button.symbolPointSize = 15
        button.frame = CGRect(x: 50, y: 50, width: 90, height: 44)
        window.addSubview(button)
        window.isHidden = false
        window.layoutIfNeeded()
        let icon = AnimatedIcon(.heart, role: .control, clock: clock)
        icon.reducesMotion = { false }
        button.animate(.heart)
        button.animatedIcon = AnimatedButtonIcon(icon: icon, on: button, configuration: button.drawnConfiguration, restInk: .label)
        button.refreshAnimatedIcon()
        button.iconSubject = "a"
        button.setSelected(false, animated: false)
        return button
    }

    private func drawings(over button: AppIconButton) -> [UIImageView] { drawings(in: button) }

    private func drawings(in button: UIButton) -> [UIImageView] {
        (button.imageView?.superview?.subviews ?? []).compactMap { $0 as? UIImageView }.filter { $0 !== button.imageView }
    }

    @Test func theStateIsThereAtTheTouchAndTheGlyphComesBack() throws {
        let button = heart()
        button.sendActions(for: .primaryActionTriggered)
        button.setContent(.init(symbol: AppSymbol.like.filled.rawValue, count: 13), animated: true)
        button.setSelected(true, animated: true)
        #expect(button.isSelected && button.content.count == 13, "the action waited")
        let glyph = try #require(button.imageView)
        let drawing = try #require(drawings(over: button).first)
        #expect(glyph.layer.mask != nil, "two hearts at once")
        #expect(abs(drawing.center.x - glyph.center.x) < 0.01 && abs(drawing.center.y - glyph.center.y) < 0.01)
        #expect(!drawing.isUserInteractionEnabled && !drawing.isAccessibilityElement)
        clock.step(42)
        #expect(glyph.layer.mask == nil && drawings(over: button).isEmpty)
    }

    @Test func tenQuickTapsLeaveTheLastStateAndNothingBehind() throws {
        let button = heart()
        for turn in 1 ... 10 {
            let isOn = !turn.isMultiple(of: 2)
            button.sendActions(for: .primaryActionTriggered)
            button.setContent(.init(symbol: isOn ? AppSymbol.like.filled.rawValue : AppSymbol.like.rawValue, count: isOn ? 13 : 12), animated: true)
            button.setSelected(isOn, animated: true)
            #expect(button.isSelected == isOn)
            clock.step(5)
        }
        for _ in 0 ..< 60 { clock.step(1) }
        #expect(!button.isSelected && button.content.symbol == AppSymbol.like.rawValue)
        #expect(button.imageView?.layer.mask == nil && drawings(over: button).isEmpty)
    }

    /// A count that comes or goes beside the glyph moves it in the button at
    /// the next layout: the drawing goes with it, in the same image, and never
    /// grows with a list that animates its rows (a comment's heart).
    @Test func theDrawingFollowsAGlyphThatMovesWithItsCount() throws {
        var configuration = UIButton.Configuration.plain()
        configuration.image = AppSymbol.like.image()
        configuration.imagePlacement = .trailing
        let button = UIButton(configuration: configuration)
        button.translatesAutoresizingMaskIntoConstraints = false
        window.addSubview(button)
        NSLayoutConstraint.activate([
            button.trailingAnchor.constraint(equalTo: window.trailingAnchor), button.topAnchor.constraint(equalTo: window.topAnchor),
        ])
        window.isHidden = false
        window.layoutIfNeeded()
        let icon = AnimatedIcon(.heart, role: .control, clock: clock)
        icon.reducesMotion = { false }
        let host = AnimatedButtonIcon(icon: icon, on: button, configuration: .init(pointSize: 12), restInk: .label)
        host.show(isOn: false, of: "a")
        let glyph = try #require(button.imageView)
        for title in ["1,234", nil] {
            let before = glyph.center.x
            UIView.animate(withDuration: 0.3) {
                host.tapped()
                host.show(isOn: title != nil, of: "a")
                button.configuration?.title = title
                window.layoutIfNeeded()
            }
            let drawing = try #require(drawings(in: button).first)
            #expect(abs(glyph.center.x - before) > 5, "precondition: the count moves the glyph")
            #expect(abs(drawing.center.x - glyph.center.x) < 0.01)
            let slides = { (layer: CALayer) in (layer.animationKeys() ?? []).filter { $0.hasPrefix("position") }.count }
            #expect(slides(drawing.layer) == slides(glyph.layer), "the drawing slides apart from the glyph")
            #expect(!(drawing.layer.animationKeys() ?? []).contains { $0.hasPrefix("bounds") }, "the drawing grows with the list")
        }
    }

    /// A sheet over the page dims its buttons: the images wear the glyph's own
    /// ink, before and under it (a place's QR, which opens one).
    @Test func theDrawingDimsWithItsButton() throws {
        let button = AppIconButton(style: .bubble(.quiet), content: .symbol(AppSymbol.qrcode.rawValue))
        button.frame = CGRect(x: 50, y: 50, width: 44, height: 44)
        window.addSubview(button)
        window.isHidden = false
        window.layoutIfNeeded()
        let icon = AnimatedIcon(.qrcode, role: .control, clock: clock)
        icon.reducesMotion = { false }
        button.animate(.qrcode)
        button.animatedIcon = AnimatedButtonIcon(icon: icon, on: button, configuration: button.drawnConfiguration, restInk: .label)
        button.refreshAnimatedIcon()
        button.sendActions(for: .primaryActionTriggered)
        let glyph = try #require(button.imageView), drawing = try #require(drawings(over: button).first)
        func ink(_ view: UIView) -> UIColor { view.tintColor.resolvedColor(with: window.traitCollection) }
        let full = ink(glyph)
        #expect(ink(drawing) == full && full == UIColor.label.resolvedColor(with: window.traitCollection))
        button.tintAdjustmentMode = .dimmed
        button.updateConfiguration()
        window.layoutIfNeeded()
        clock.step(5)
        #expect(ink(glyph) != full, "precondition: the button dims its glyph")
        #expect(ink(drawing) == ink(glyph))
    }

    @Test func anotherPostStopsIt() {
        let button = heart()
        button.sendActions(for: .primaryActionTriggered)
        button.setSelected(true, animated: true)
        #expect(!drawings(over: button).isEmpty)
        button.iconSubject = "b"
        button.setSelected(true, animated: false)
        #expect(drawings(over: button).isEmpty && button.isSelected)
    }

    /// One motion: the system's replace does not run under the animation,
    /// where a quick second tap uncovered it (filmed 2026-12-27).
    @Test func theSystemsReplaceGivesWay() {
        let button = heart()
        button.sendActions(for: .primaryActionTriggered)
        button.setSelected(true, animated: true)
        button.setContent(.init(symbol: AppSymbol.like.filled.rawValue, count: 13), animated: true)
        #expect(button.animatedIcon?.isMoving == true)
        #expect(button.configuration?.symbolContentTransition == nil)
        clock.step(5)
        button.sendActions(for: .primaryActionTriggered)
        button.setSelected(false, animated: true)
        button.setContent(.init(symbol: AppSymbol.like.rawValue, count: 12), animated: true)
        #expect(button.configuration?.symbolContentTransition == nil)
    }

    @Test func theButtonsBounceGivesWay() {
        let button = heart()
        button.bouncesSymbolOnTap = true
        button.sendActions(for: .primaryActionTriggered)
        #expect(button.iconAnswersTap)
    }

    private nonisolated static let configurations: [UIImage.SymbolConfiguration] = [
        .init(pointSize: 19, weight: .semibold), .init(pointSize: 19, weight: .semibold, scale: .medium), .init(textStyle: .body),
    ]

    /// The images stand on the glyph at its own size, whether or not its
    /// configuration names a scale: the author line's names none, and its
    /// star shrank by a quarter at the touch (filmed 2026-12-27).
    @Test(arguments: configurations)
    func aConfiguredButtonsIconKeepsItsSize(_ configuration: UIImage.SymbolConfiguration) throws {
        let button = UIButton(type: .custom)
        var face = UIButton.Configuration.plain()
        face.contentInsets = .zero
        face.baseForegroundColor = .black
        face.image = AppSymbol.save.image(configuration)
        button.configuration = face
        button.frame = CGRect(x: 20, y: 20, width: 60, height: 60)
        window.addSubview(button)
        window.isHidden = false
        window.layoutIfNeeded()
        let glyph = try #require(button.imageView)
        let still = try #require(ink(of: glyph, in: button), "the glyph drew nothing")
        let icon = AnimatedIcon(.star, role: .control, clock: clock)
        icon.reducesMotion = { false }
        let host = AnimatedButtonIcon(icon: icon, on: button, configuration: configuration, restInk: .black)
        host.tapped()
        #expect(host.show(isOn: true))
        let drawing = try #require(drawings(in: button).first)
        let first = try #require(ink(of: drawing, in: button), "the first image drew nothing")
        #expect(abs(first.width - still.width) <= 1 && abs(first.height - still.height) <= 1, "\(still) became \(first)")
        #expect(abs(first.midX - still.midX) <= 1 && abs(first.midY - still.midY) <= 1, "\(still) moved to \(first)")
    }

    /// The box of what `view` draws, in `button`'s space at 3 pixels a point.
    private func ink(of view: UIImageView, in button: UIButton) -> CGRect? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = false
        let place = view.convert(view.bounds, to: button)
        let shot = UIGraphicsImageRenderer(bounds: button.bounds, format: format).image { renderer in
            renderer.cgContext.translateBy(x: place.minX, y: place.minY)
            view.layer.render(in: renderer.cgContext)
        }
        guard let image = shot.cgImage, let context = CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let data = context.data else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        var box = CGRect.null
        for y in 0 ..< image.height {
            for x in 0 ..< image.width where bytes[(y * image.width + x) * 4 + 3] > 127 {
                box = box.union(CGRect(x: x, y: y, width: 1, height: 1))
            }
        }
        return box.isNull ? nil : box
    }

    /// A state from elsewhere is shown still: the system's replace never runs
    /// on an icon with its own motion, tapped before or not (a card's star
    /// beside the bar's, filmed 2026-12-27).
    @Test func theSystemsReplaceNeverRunsBesideItsOwnMotion() {
        let button = AppIconButton(style: .glyph, content: .symbol(AppSymbol.save.rawValue))
        button.animate(.star)
        button.setContent(.symbol(AppSymbol.saved.rawValue), selected: true, animated: false)
        #expect(button.configuration?.symbolContentTransition == nil)
    }

    /// Nor does UIKit's fade of the tint, under the icon's animation or
    /// where another button of the same post was tapped.
    @Test(arguments: [true, false]) func itsTintNeverFadesBesideItsOwnMotion(isTapped: Bool) throws {
        let button = AppIconButton(style: .glyph, content: .symbol(AppSymbol.save.rawValue))
        button.selectedTint = SaveStar.tint
        button.animate(.star)
        button.frame = CGRect(x: 50, y: 50, width: 44, height: 44)
        window.addSubview(button)
        window.isHidden = false
        window.layoutIfNeeded()
        if isTapped { button.sendActions(for: .primaryActionTriggered) }
        UIView.animate(withDuration: 0.3) {
            button.setContent(.symbol(AppSymbol.saved.rawValue), animated: true)
            button.setSelected(true, animated: true)
            window.layoutIfNeeded()
        }
        let glyph = try #require(button.imageView)
        #expect(button.isSelected && glyph.tintColor == SaveStar.tint)
        #expect(!(glyph.layer.animationKeys() ?? []).contains { $0.hasPrefix("contentsMultiplyColor") })
    }

    /// A list scrolled past makes none: the first tap does, from what is shown.
    @Test func theFirstTapMakesTheIcon() {
        let button = AppIconButton(style: .glyph, content: .symbol(AppSymbol.saved.rawValue))
        button.animate(.star)
        window.addSubview(button)
        window.isHidden = false
        button.setSelected(true, animated: false)
        #expect(!button.debugHasIcon)
        button.sendActions(for: .primaryActionTriggered)
        #expect(button.debugHasIcon && !button.debugIconMoves, "it moves before its state changed")
        button.setSelected(false, animated: true)
        #expect(button.debugIconMoves)
        button.stopIcon()
        #expect(!button.debugIconMoves)
    }
}
