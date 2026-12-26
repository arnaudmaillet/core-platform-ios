import Testing
import UIKit
@testable import DesignSystem

/// The sheets the eye decides on (#3165): every glyph `OpticalCentre` moves,
/// in a round button laid out by UIKit, before and after, its outline on the
/// light and its fill on the dark; then every glyph past the limit that stays
/// where it is, and why.
///
/// Written only when a run asks for them, as `SymbolContactSheetTests`:
/// `TEST_RUNNER_BOARD_DIR=<dir> xcodebuild test …` writes
/// `<dir>/optical-centre-moved.png` and `<dir>/optical-centre-settled.png`.
@MainActor
struct OpticalCentreSheetTests {
    private static let side: CGFloat = 44

    @Test func writesTheSheetsWhenAsked() throws {
        guard let dir = ProcessInfo.processInfo.environment["BOARD_DIR"] else { return }
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        window.isHidden = false
        defer {
            window.subviews.forEach { $0.removeFromSuperview() }
            window.isHidden = true
        }
        let moved = AppSymbol.allCases.filter { OpticalCentre.leans[$0] != nil }
        try sheet(moved, columns: 4, cell: CGSize(width: 214, height: 72), to: dir + "/optical-centre-moved.png") { symbol, origin, context in
            let lean = OpticalCentre.lean(of: symbol)
            label("\(symbol.rawValue.dropFirst(5))  \(points(-lean.horizontal, "→", "←"))\(points(-lean.vertical, "↓", "↑"))", at: origin, width: 206)
            for (index, face) in [(symbol, false, false), (symbol, true, false), (symbol.filled, false, true), (symbol.filled, true, true)].enumerated() {
                let x = origin.x + CGFloat(index) * (Self.side + 5) + (index > 1 ? 8 : 0)
                try draw(face.0, centred: face.1, dark: face.2, at: CGPoint(x: x, y: origin.y + 18), in: window, context)
            }
        }
        let settled = AppSymbol.allCases.filter { OpticalCentre.settled[$0] != nil }
        try sheet(settled, columns: 2, cell: CGSize(width: 428, height: 72), to: dir + "/optical-centre-settled.png") { symbol, origin, context in
            label("\(symbol.rawValue.dropFirst(5))", at: origin, width: 420)
            try draw(symbol, centred: true, dark: false, at: CGPoint(x: origin.x, y: origin.y + 18), in: window, context)
            try draw(symbol.filled, centred: true, dark: true, at: CGPoint(x: origin.x + Self.side + 5, y: origin.y + 18), in: window, context)
            label(OpticalCentre.settled[symbol] ?? "", at: CGPoint(x: origin.x + 104, y: origin.y + 26), width: 310)
        }
    }

    /// A move at the size a bar draws, in points.
    private func points(_ perPoint: CGFloat, _ forward: String, _ back: String) -> String {
        let value = perPoint * 17
        return abs(value) < 0.05 ? "" : " \(value > 0 ? forward : back)\(String(format: "%.1f", abs(value)))"
    }

    private func sheet(
        _ symbols: [AppSymbol], columns: Int, cell: CGSize, to path: String,
        _ body: (AppSymbol, CGPoint, CGContext) throws -> Void
    ) throws {
        let rows = (symbols.count + columns - 1) / columns
        let size = CGSize(width: cell.width * CGFloat(columns) + 16, height: cell.height * CGFloat(rows) + 16)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        var failure: Error?
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            for (index, symbol) in symbols.enumerated() {
                let origin = CGPoint(x: 8 + CGFloat(index % columns) * cell.width, y: 8 + CGFloat(index / columns) * cell.height)
                do { try body(symbol, origin, context.cgContext) } catch { failure = failure ?? error }
            }
        }
        if let failure { throw failure }
        try #require(image.pngData()).write(to: URL(fileURLWithPath: path))
        print("[optical] \(path)")
    }

    private func label(_ text: String, at origin: CGPoint, width: CGFloat) {
        (text as NSString).draw(
            in: CGRect(x: origin.x, y: origin.y, width: width, height: 40),
            withAttributes: [.font: UIFont.systemFont(ofSize: 10), .foregroundColor: UIColor.darkGray]
        )
    }

    /// The glyph in a round button of the bar's size, laid out by UIKit.
    private func draw(_ symbol: AppSymbol, centred: Bool, dark: Bool, at origin: CGPoint, in window: UIWindow, _ context: CGContext) throws {
        let plain = try #require(symbol.image(UIImage.SymbolConfiguration(textStyle: .body, scale: .large)))
        var configuration = UIButton.Configuration.filled()
        if centred { configuration.setGlyphAlone(plain) } else { configuration.image = plain }
        configuration.contentInsets = .zero
        configuration.cornerStyle = .capsule
        configuration.baseBackgroundColor = dark ? UIColor(white: 0.15, alpha: 1) : UIColor(white: 0.92, alpha: 1)
        configuration.baseForegroundColor = dark ? .white : .black
        let button = UIButton(configuration: configuration)
        button.frame = CGRect(x: 0, y: 0, width: Self.side, height: Self.side)
        window.addSubview(button)
        button.layoutIfNeeded()
        context.saveGState()
        context.translateBy(x: origin.x, y: origin.y)
        button.layer.render(in: context)
        context.restoreGState()
        button.removeFromSuperview()
    }
}
