import LaunchArguments
import UIKit

#if DEBUG
// `-map-swipe-path`: scripted one-finger swipes for the simulator's
// captures (#2948), where no touch can be drawn — a turn mid-slide, a slide
// that loses its aim, a touch while a step lands.

extension MapboxCanvas {
    /// One scripted swipe: after `pause` seconds, the finger goes through
    /// `points` (a translation from where it touched, reached in `seconds`),
    /// read every 1/120 s as a pan would be, then lifts, still.
    struct SwipePathGesture {
        let pause: Double
        let points: [(translation: CGVector, seconds: Double)]

        /// `<pause>:<x>,<y>,<seconds>;<x>,<y>,<seconds>…` gestures separated
        /// by `/`. Nil when the text is not one.
        static func parse(_ text: String) -> [SwipePathGesture]? {
            let gestures = text.split(separator: "/").compactMap { gesture -> SwipePathGesture? in
                let halves = gesture.split(separator: ":")
                guard halves.count == 2, let pause = Double(halves[0]) else { return nil }
                let points = halves[1].split(separator: ";").compactMap { point -> (CGVector, Double)? in
                    let numbers = point.split(separator: ",").compactMap { Double($0) }
                    guard numbers.count == 3 else { return nil }
                    return (CGVector(dx: numbers[0], dy: numbers[1]), numbers[2])
                }
                return points.isEmpty ? nil : SwipePathGesture(pause: pause, points: points)
            }
            return gestures.isEmpty ? nil : gestures
        }
    }

    /// `-map-swipe-path`: the gestures, the first 10 s after launch; each
    /// frame of the slide logs the aimed face's drawn width.
    func startSwipePathIfAsked() {
        guard let text = LaunchArgument.mapSwipePath.value(),
              let gestures = SwipePathGesture.parse(text) else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(10))
            for gesture in gestures {
                try? await Task.sleep(for: .seconds(gesture.pause))
                await self?.playSwipePath(gesture)
            }
        }
    }

    private func playSwipePath(_ gesture: SwipePathGesture) async {
        let started = CACurrentMediaTime()
        print(String(format: "MAPFACES swipe-path down t=%.3f", started))
        var from = CGVector.zero
        var finger = CGVector.zero
        // The debug overlay's trace (#2981): the finger lands on the focused
        // face, as a thumb would.
        let touch = snappedNav.focusedID.flatMap { id in snappedCandidates().first { $0.id == id }?.centre }
            ?? snappedFocusSpot
        snappedNav.debugNote(.swipeBegan(at: touch))
        for point in gesture.points {
            let frames = max(1, Int((point.seconds * 120).rounded()))
            for frame in 1...frames {
                let along = Double(frame) / Double(frames)
                let last = finger
                finger = CGVector(
                    dx: from.dx + (point.translation.dx - from.dx) * along,
                    dy: from.dy + (point.translation.dy - from.dy) * along
                )
                snappedNav.debugNote(.swipeMoved(
                    at: CGPoint(x: touch.x + finger.dx, y: touch.y + finger.dy), translation: finger,
                    speed: hypot(finger.dx - last.dx, finger.dy - last.dy) * 120
                ))
                snappedNav.scrub(translation: finger, speed: 0)
                logSwipePathFrame(finger, since: started)
                try? await Task.sleep(for: .milliseconds(8))
            }
            from = point.translation
        }
        print(String(format: "MAPFACES swipe-path lifted t=%.3f", CACurrentMediaTime()))
        snappedNav.fingerLifted(translation: finger, speed: 0)
    }

    private func logSwipePathFrame(_ finger: CGVector, since started: CFTimeInterval) {
        let aimed = faces.scrub.liftedID
        let width = aimed.flatMap { faceFrame(of: $0)?.frame.width } ?? 0
        print(String(
            format: "MAPFACES swipe-path t=%.3f finger=(%.0f,%.0f) aimed=%@ width=%.1f",
            CACurrentMediaTime() - started, finger.dx, finger.dy, aimed ?? "-", width
        ))
    }
}
#endif
