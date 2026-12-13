import Testing
import UIKit
@testable import DesignSystem

/// The owner's contact sheet (#2877): for every glyph, its recipe's preview
/// (`dev/symbols/<folder>/previews`), then the glyph as the app draws it at
/// 12, 17 and 34 pt, then beside a title in a button laid out by UIKit, as the
/// profile draws its website (`UIButton.Configuration.inlineLink`).
///
/// Written only when a run asks for it, as the back indicator's board:
/// `TEST_RUNNER_BOARD_DIR=<dir> xcodebuild test …` writes
/// `<dir>/symbols-contact-sheet.png`.
@MainActor
struct SymbolContactSheetTests {
    static let columns = 4
    static let cell = CGSize(width: 300, height: 92)
    static let sizes: [CGFloat] = [12, 17, 34]
    static let wrapping: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byWordWrapping
        return style
    }()

    @Test func writesTheContactSheetWhenAsked() throws {
        guard let dir = ProcessInfo.processInfo.environment["BOARD_DIR"] else { return }
        let symbols = AppSymbol.allCases
        let rows = (symbols.count + Self.columns - 1) / Self.columns
        let header: CGFloat = 52
        let size = CGSize(width: Self.cell.width * CGFloat(Self.columns), height: header + Self.cell.height * CGFloat(rows))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 200))
        window.overrideUserInterfaceStyle = .light
        window.isHidden = false
        defer {
            window.subviews.forEach { $0.removeFromSuperview() }
            window.isHidden = true
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let sheet = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let legend = "Each glyph: its recipe's preview (dev/symbols) · as drawn at 12, 17 and 34 pt · beside a title (footnote glyph, semibold subheadline, as the profile's website). Rendered by SymbolContactSheetTests."
            (legend as NSString).draw(
                in: CGRect(x: 12, y: 10, width: size.width - 24, height: header - 12),
                withAttributes: [.font: UIFont.systemFont(ofSize: 12), .foregroundColor: UIColor.darkGray, .paragraphStyle: Self.wrapping]
            )
            for (index, symbol) in symbols.enumerated() {
                let origin = CGPoint(
                    x: CGFloat(index % Self.columns) * Self.cell.width,
                    y: header + CGFloat(index / Self.columns) * Self.cell.height
                )
                draw(symbol, at: origin, in: context.cgContext, window: window)
            }
        }
        let url = URL(fileURLWithPath: dir).appendingPathComponent("symbols-contact-sheet.png")
        try #require(sheet.pngData()).write(to: url)
        print("[symbols] contact sheet \(url.path)")
    }

    private func draw(_ symbol: AppSymbol, at origin: CGPoint, in context: CGContext, window: UIWindow) {
        UIColor(white: 0.85, alpha: 1).setStroke()
        UIBezierPath(rect: CGRect(origin: origin, size: Self.cell).insetBy(dx: 0.5, dy: 0.5)).stroke()
        (symbol.rawValue as NSString).draw(
            at: CGPoint(x: origin.x + 8, y: origin.y + 5),
            withAttributes: [.font: UIFont.monospacedSystemFont(ofSize: 10, weight: .regular), .foregroundColor: UIColor.gray]
        )
        let line = origin.y + 22
        var x = origin.x + 8
        // The preview, cropped to its ink, in a 40-point square.
        if let url = SymbolSourceTests.previews[symbol.rawValue], let preview = UIImage(contentsOfFile: url.path)?.cgImage,
           let box = SymbolSourceTests.Coverage(preview, onWhite: true).inkBox,
           let cropped = preview.cropping(to: CGRect(x: box.minX, y: box.minY, width: box.maxX - box.minX + 1, height: box.maxY - box.minY + 1)) {
            let side: CGFloat = 40
            let fit = side / CGFloat(max(cropped.width, cropped.height))
            let drawn = CGSize(width: CGFloat(cropped.width) * fit, height: CGFloat(cropped.height) * fit)
            UIImage(cgImage: cropped).draw(in: CGRect(
                x: x + (side - drawn.width) / 2, y: line + (side - drawn.height) / 2, width: drawn.width, height: drawn.height
            ))
            UIColor.systemRed.withAlphaComponent(0.25).setStroke()
            UIBezierPath(rect: CGRect(x: x, y: line, width: side, height: side)).stroke()
        }
        x += 52
        // As drawn, each image's own box outlined.
        for size in Self.sizes {
            guard let image = symbol.image(AppSymbol.fixed(size)) else { continue }
            let frame = CGRect(x: x, y: line + 20 - image.size.height / 2, width: image.size.width, height: image.size.height)
            UIColor.systemBlue.withAlphaComponent(0.2).setStroke()
            UIBezierPath(rect: frame).stroke()
            image.withTintColor(.black, renderingMode: .alwaysOriginal).draw(in: frame)
            x += image.size.width + 10
        }
        // Beside a title, laid out by UIKit and drawn from its layers.
        var configuration = UIButton.Configuration.inlineLink(symbol: symbol.rawValue, ink: .black)
        configuration.title = "example.com"
        let button = UIButton(configuration: configuration)
        window.addSubview(button)
        let fitted = button.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        button.frame = CGRect(origin: .zero, size: fitted)
        button.layoutIfNeeded()
        context.saveGState()
        context.translateBy(x: origin.x + 8, y: origin.y + Self.cell.height - fitted.height - 6)
        button.layer.render(in: context)
        context.restoreGState()
        button.removeFromSuperview()
    }
}
