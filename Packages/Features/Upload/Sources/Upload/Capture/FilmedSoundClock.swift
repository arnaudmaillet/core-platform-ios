import Foundation

/// Where a sound must be while a take is filmed to it (#3113), so that the clips,
/// joined, still fit it: the first plays it from the chosen start, each next one
/// from where the film stops, to the frame.
///
/// ⚠️ **COUNTED FROM THE FIRST PICTURE IN THE FILE, NOT FROM THE FINGER.** A
/// recording asked for opens a tenth of a second or more later, a different while
/// each time. Counted from the tap, every clip would be early by its own wait, and
/// a take of several clips could not be put right by moving the sound once.
///
/// ⚠️ **AND `filmed` IS THE LENGTH THE CLIPS ARE JOINED BY**
/// (`CaptureStitcher.filmSeconds`), not what the output said it recorded. The two
/// can differ by a frame, and a frame per clip adds up over a take.
///
/// ⚠️ **NOTHING IS ADDED FOR THE OUTPUT'S OWN DELAY.** `AVPlayer` starts so that the
/// sound is HEARD at the host time it is given, on the speaker as on AirPods, whose
/// delay is about a sixth of a second. Adding it here would count it twice.
struct FilmedSoundClock: Equatable, Sendable {
    /// Where the author starts the sound, in seconds of it.
    let start: Double
    /// How much film the take held before this clip.
    let filmed: Double
    /// When this clip's first picture was taken, on the host clock.
    let openedAt: Double

    /// How long the player is given to start on time.
    static let lead = 0.08

    /// Where the sound must be heard at `host`.
    func position(at host: Double) -> Double {
        start + filmed + max(host - openedAt, 0)
    }

    /// When to start the sound, asked at `now`, and from where: always a little
    /// ahead, so it joins the film already in step instead of catching up.
    func cue(at now: Double) -> (position: Double, host: Double) {
        let host = max(now, openedAt) + Self.lead
        return (position(at: host), host)
    }
}
