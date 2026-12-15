import DesignSystem
import UIKit

/// The editor's Redo (#2957): the owner's undo turned to face forward, as the
/// family draws no redo of its own (its table maps `arrow.uturn.forward` to
/// `core.undo`).
///
/// ⚠️ **A BITMAP, MIRRORED.** A bar item draws a symbol image the right way
/// round whatever its orientation (`withHorizontallyFlippedOrientation()` is
/// ignored, measured on iOS 27), so the glyph is drawn into a template, at
/// the size a bar draws its symbols (the body style, large scale), the size
/// the undo beside it stands at.
enum RedoGlyph {
    static func image() -> UIImage? {
        let configuration = UIImage.SymbolConfiguration(textStyle: .body, scale: .large)
        guard let glyph = AppSymbol.undo.image(role: .control, configuration) else { return nil }
        let mirrored = UIGraphicsImageRenderer(size: glyph.size).image { context in
            context.cgContext.translateBy(x: glyph.size.width, y: 0)
            context.cgContext.scaleBy(x: -1, y: 1)
            glyph.draw(at: .zero)
        }
        return mirrored
            .withBaselineOffset(fromBottom: glyph.baselineOffsetFromBottom ?? 0)
            .withRenderingMode(.alwaysTemplate)
    }
}
