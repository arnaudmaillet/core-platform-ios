import DesignSystem
import UIKit

/// The header's flip: the camera and its two arrows, over the picture.
extension CaptureViewController {
    func makeFlipItem() -> UIBarButtonItem {
        let flip = UIBarButtonItem()
        flip.primaryAction = UIAction { [weak self, weak flip] _ in
            guard let self else { return }
            // Its arrows turn on its own tap (#3179), not on a double tap on
            // the picture, nor on a tap that turns nothing.
            if canFlip { flip?.animatedIcon?.tapped() }
            self.flip()
        }
        flip.image = BarItems.glyph(AppSymbol.cameraFlip.image(role: .overMedia))
        flip.identifier = Self.flipItemID
        flip.accessibilityLabel = "Switch camera"
        flip.sharesBackground = false
        flip.animate(.cameraFlip) { [weak self] in
            self?.navigationController?.navigationBar.traitCollection ?? .current
        }
        return flip
    }

    /// Refused while a clip records or the camera is at work.
    var canFlip: Bool { !isRecording && !isBusy }
}
