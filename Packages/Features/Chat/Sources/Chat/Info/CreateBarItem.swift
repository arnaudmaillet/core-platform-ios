import DesignSystem
import UIKit

/// "Create" at the top right of a form that makes a conversation (#3270): the
/// new channel's, and the new group's name.
///
/// At work, the word gives way to the bar's loader at once, and the inputs
/// take no more typing. They turn grey only if the answer is slow
/// (`LoaderGate`), so a quick one does not make them flash (#2270).
@MainActor
final class CreateBarItem {
    private let id: String
    private let inputs: [UIView]
    private let grey: (Bool) -> Void
    private let clock: LoadingClock
    private let onTap: () -> Void
    private weak var screen: UIViewController?
    private var isAtWork = false
    private lazy var gate = LoaderGate(clock: clock) { [weak self] shown in self?.grey(shown) }
    private lazy var item = BarItems.title(id: id, title: "Create", prominent: true) { [weak self] in self?.onTap() }

    /// `inputs` are locked while it works; `grey` dims them, or stops dimming.
    init(
        id: String, on screen: UIViewController, inputs: [UIView], clock: LoadingClock = .system,
        grey: @escaping (Bool) -> Void, onTap: @escaping () -> Void
    ) {
        self.id = id
        self.screen = screen
        self.inputs = inputs
        self.clock = clock
        self.grey = grey
        self.onTap = onTap
        screen.setOwnTrailingBarItems([item], animated: false)
    }

    var isEnabled: Bool {
        get { item.isEnabled }
        set { item.isEnabled = newValue }
    }

    func start() {
        guard !isAtWork else { return }
        isAtWork = true
        lock(true)
        show(BarItems.busy(id: id, label: "Creating"))
        gate.begin()
    }

    /// The word comes back, and the inputs with it; then `done`. At once,
    /// unless the inputs have only just turned grey.
    func stop(_ done: @escaping @MainActor () -> Void) {
        gate.end { [weak self] in
            guard let self else { return }
            if isAtWork {
                isAtWork = false
                lock(false)
                show(item)
            }
            done()
        }
    }

    private func lock(_ locked: Bool) {
        for input in inputs { input.isUserInteractionEnabled = !locked }
    }

    /// One identifier for both: the bar turns one into the other.
    private func show(_ item: UIBarButtonItem) {
        screen?.setOwnTrailingBarItems([item], animated: screen?.viewIfLoaded?.window != nil)
    }
}
