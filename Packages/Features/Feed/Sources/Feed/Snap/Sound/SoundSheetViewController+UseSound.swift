import CoreNavigation
import DesignSystem
import FeedInterface
import UIKit

/// "Use this sound" (#3113): the sound is made ready while the sheet stands, its
/// progress on the button, then the sheet goes and the camera opens with it.
///
/// ⚠️ **THE SHEET WAITS, THE CAMERA DOES NOT.** A sound streamed from the network
/// has to be a file before a clip can be filmed to it. Fetched behind an open
/// camera, the first take could start before it was there.
extension SoundSheetViewController {
    func useSound() {
        guard let onUseSound, soundPreparation == nil else { return }
        // "Use" opens the camera: a guest signs up first, then lands in it.
        MemberGates.perform(.useSound, from: self) { [weak self] in
            self?.prepareSound(with: onUseSound)
        }
    }

    private func prepareSound(with use: @escaping UseSoundAction) {
        let sound = sound.credited(to: authorHandle)
        soundPreparation = Task { [weak self] in
            do {
                let openCamera = try await use(sound) { [weak self] fraction in self?.showPreparing(fraction) }
                guard !Task.isCancelled else { return }
                self?.closePresentation(completion: openCamera)
            } catch {
                guard !Task.isCancelled, let self else { return }
                showPreparing(nil)
                Feedback.failure("Couldn't get this sound", from: self)
            }
            self?.soundPreparation = nil
        }
    }

    /// The button, wherever the sheet's toolbar shows it: at work and saying how
    /// far, or nil for its own word back. Never told for a sound already on the
    /// device: the sheet then goes at once.
    func showPreparing(_ fraction: Double?) {
        let shown = (navigationController?.toolbar.items ?? []) + [useItem].compactMap { $0 }
        let title = fraction.map { "Getting the sound… \(Int(($0 * 100).rounded()))%" } ?? "Use this sound"
        for item in shown where item.identifier == "soundSheet.use" {
            BarItems.update(stretched: item, title: title, prominent: true, busy: fraction != nil)
        }
    }
}
