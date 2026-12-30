import Testing
import UIKit
@testable import DesignSystem

/// A view in an icon button's symbol's place (#3216: the viewer's reactions in
/// a post's ♥): on the symbol's centre, off the count, the symbol clear, and
/// the button's own size and count as without it.
@MainActor
@Suite(.serialized)
struct GlyphStandInTests {
    private final class Square: UIView {
        let side: CGFloat
        init(_ side: CGFloat) {
            self.side = side
            super.init(frame: CGRect(x: 0, y: 0, width: side, height: side))
        }
        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
        override var intrinsicContentSize: CGSize { CGSize(width: side, height: side) }
    }

    private func button(count: Int?, rightToLeft: Bool = false) -> AppIconButton {
        let button = AppIconButton(style: .glyph, content: .init(symbol: "heart", count: count), dims: false)
        if rightToLeft { button.semanticContentAttribute = .forceRightToLeft }
        button.bounds.size = button.fittingSize(for: button.content)
        button.layoutIfNeeded()
        return button
    }

    @Test(arguments: [nil, 7, 74_000], [false, true])
    func itStandsOnTheSymbolAndOffTheCount(_ count: Int?, _ rightToLeft: Bool) throws {
        let button = button(count: count, rightToLeft: rightToLeft)
        let size = button.fittingSize(for: button.content)
        let glyph = try #require(button.imageView)
        for side in [22, 30] as [CGFloat] {
            let square = Square(side)
            button.glyphStandIn = square
            button.layoutIfNeeded()
            let place = glyph.convert(glyph.bounds, to: button)
            #expect(abs(square.frame.midY - place.midY) < 0.01)
            if count == nil {
                #expect(abs(square.frame.midX - place.midX) < 0.01)
            } else {
                let title = try #require(button.titleLabel)
                let text = title.convert(title.bounds, to: button)
                #expect(rightToLeft ? square.frame.minX >= text.maxX + 0.9 : square.frame.maxX <= text.minX - 0.9)
                #expect(abs(square.frame.midX - place.midX) < 6, "it left the symbol's place")
            }
            #expect(button.fittingSize(for: button.content) == size, "the button's size changed")
        }
        #expect(button.subviews.count { $0 is Square } == 1, "the last one stayed")
        button.glyphStandIn = nil
        #expect(!button.subviews.contains { $0 is Square })
    }

    /// The symbol goes clear and comes back in its own colour; a tap plays no
    /// animation of a symbol that is not on show.
    @Test func theSymbolGivesWayAndItsAnimationWithIt() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 200, height: 100))
        window.isHidden = false
        let button = button(count: 3)
        button.selectedTint = .red
        button.animate(.heart)
        window.addSubview(button)
        defer {
            button.removeFromSuperview()
            window.isHidden = true
        }
        button.setSelected(true, animated: false)
        let ink = { button.configuration?.imageColorTransformer?(UIColor.black) }
        #expect(ink() == .red)
        button.glyphStandIn = Square(22)
        #expect(ink() == .clear)
        button.sendActions(for: .primaryActionTriggered)
        #expect(!button.debugHasIcon, "the ♥ played under the reactions")
        button.glyphStandIn = nil
        #expect(ink() == .red)
    }
}
