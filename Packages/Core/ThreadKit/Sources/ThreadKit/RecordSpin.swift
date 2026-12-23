import DesignSystem
import QuartzCore

extension CALayer {
    static let recordSpinKey = "sound.recordSpin"

    /// Turns the layer like a record while its sound plays — one turn in
    /// eight seconds — and stops it WHERE IT IS: paused in place rather than
    /// removed, so the next play turns it on from there instead of snapping
    /// back upright. Shared by the sound sheet's artwork and the feed's cover.
    ///
    /// Still under Reduce Motion and Low Power Mode, and while the app rests
    /// (`IdleCalm`) (#580): an endless turn keeps the screen redrawing every
    /// frame for as long as the sound plays. The sound itself goes on.
    @MainActor
    public func setRecordSpinning(_ spinning: Bool, reducesMotion: Bool = MotionPreference.stillsDecoration) {
        let spinning = spinning && !reducesMotion
        if spinning {
            if animation(forKey: Self.recordSpinKey) == nil {
                let spin = CABasicAnimation(keyPath: "transform.rotation.z")
                spin.fromValue = 0
                spin.toValue = CGFloat.pi * 2
                spin.duration = 8
                spin.repeatCount = .infinity
                spin.isRemovedOnCompletion = false
                add(spin, forKey: Self.recordSpinKey)
            }
            guard speed == 0 else { return }
            let paused = timeOffset
            speed = 1
            timeOffset = 0
            beginTime = 0
            beginTime = convertTime(CACurrentMediaTime(), from: nil) - paused
        } else if animation(forKey: Self.recordSpinKey) != nil, speed != 0 {
            let paused = convertTime(CACurrentMediaTime(), from: nil)
            speed = 0
            timeOffset = paused
        }
    }

    /// Takes the turn away whole, back upright: a cover that becomes a
    /// square (#3143) must not keep the angle it was paused at.
    @MainActor
    func removeRecordSpin() {
        guard animation(forKey: Self.recordSpinKey) != nil || speed == 0 else { return }
        removeAnimation(forKey: Self.recordSpinKey)
        speed = 1
        timeOffset = 0
        beginTime = 0
    }
}
