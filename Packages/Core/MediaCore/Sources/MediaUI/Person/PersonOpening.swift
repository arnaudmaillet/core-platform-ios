import MediaCore
import UIKit

/// WHAT A TAP ON A PERSON DOES, in one place (#2145, #2594). Each screen used
/// to wire its own: a conversation's pill did one thing while a post's did
/// another (#2144).
///
/// **A person shown beside content** (a post's author band, a History row's
/// author, the full-screen post's author pill, a text page's caption face, a
/// conversation's correspondent pill):
/// - a tap opens the PROFILE, pushed, on the stub the host knows (#800);
/// - nothing else: no hold, no haptic, no custom action. VoiceOver's
///   activation is the tap.
///
/// **No person, no action:** while `hasPerson` answers false (a group with
/// no handler, an id not known yet), a tap does nothing; it works again as
/// soon as it answers true — it is read when the gesture fires.
///
/// The host keeps the route (`open`): MediaCore knows no routes, the
/// screen's view model does (`.profile`).
@MainActor
public final class PersonOpening: NSObject {
    /// Whether there is a person to open now; read as a tap lands.
    public var hasPerson: () -> Bool = { true }
    /// A tap: the person's profile, pushed — or the host's own answer (a
    /// group's info, a pill's sound line).
    public var open: (() -> Void)?

    private let tap = UITapGestureRecognizer()

    /// Attaches the tap to `view`, the person's container.
    public init(on view: UIView) {
        super.init()
        tap.addTarget(self, action: #selector(tapped))
        view.addGestureRecognizer(tap)
    }

    @objc private func tapped() { tapRecognised() }

    /// The tap's answer: `open`, when there is a person.
    func tapRecognised() {
        guard hasPerson(), let open else { return }
        open()
    }

    #if DEBUG
    /// A tap, as a finger's would land. Tests.
    public func debugTap() { tapRecognised() }
    #endif
}
