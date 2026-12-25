#if DEBUG
import LaunchArguments
import UIKit

/// Where the quick composer's field stands against the keys, frame by frame
/// (#3170): `-quick-composer-probe [<step>@<ms>,…]`.
///
/// Each display frame prints the field as drawn (its presentation layer) and
/// the keyboard guide's top as drawn; the keyboard's notifications are timed,
/// and so is the start the field's motion was given. The steps run from the
/// composer's first appearance: `down` (a touch outside), `up` (the bar's
/// field tapped again), `panel` (the emote button), `line` and `long` (a
/// draft), and `stall@<ms>`: every commit that carries the keys takes that
/// much longer, as on a loaded main thread.
///
/// ⚠️ THE KEYS ARE DRAWN BY ANOTHER PROCESS: the guide says where this app
/// thinks they are, only a recording where they are. `sticks@0` draws two for
/// it: the guide's top (green, at the trailing edge) and the field's height
/// (magenta, beside it).
@MainActor
final class QuickComposerProbe {
    static var isOn: Bool { LaunchArgument.quickComposerProbe.isPassed() }

    private weak var composer: QuickComposer?
    private var link: CADisplayLink?
    private let guideTracker = StallingView()
    private let fieldStick = UIView()
    private var observers: [NSObjectProtocol] = []
    private var origin: CFTimeInterval = 0
    private var ranScript = false
    private var stall = 0.0
    private var reopen: (() -> Void)?

    func watch(_ composer: QuickComposer, reopen: @escaping () -> Void) {
        self.composer = composer
        self.reopen = reopen
        let host = composer.host, field = composer.bar.field
        for stick in [guideTracker, fieldStick] {
            stick.isUserInteractionEnabled = false
            stick.translatesAutoresizingMaskIntoConstraints = false
        }
        host.addSubview(guideTracker)
        composer.rider.addSubview(fieldStick)
        NSLayoutConstraint.activate([
            guideTracker.topAnchor.constraint(equalTo: host.keyboardLayoutGuide.topAnchor),
            guideTracker.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            guideTracker.widthAnchor.constraint(equalToConstant: 6),
            guideTracker.heightAnchor.constraint(equalToConstant: 40),
            fieldStick.topAnchor.constraint(equalTo: field.topAnchor),
            fieldStick.bottomAnchor.constraint(equalTo: field.bottomAnchor),
            fieldStick.trailingAnchor.constraint(equalTo: host.trailingAnchor, constant: -8),
            fieldStick.widthAnchor.constraint(equalToConstant: 6),
        ])
        guard link == nil else { return }
        origin = CACurrentMediaTime()
        let link = CADisplayLink(target: self, selector: #selector(step(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
        for name in [UIResponder.keyboardWillShowNotification, UIResponder.keyboardDidShowNotification,
                     UIResponder.keyboardWillHideNotification, UIResponder.keyboardDidHideNotification] {
            observers.append(NotificationCenter.default.addObserver(
                forName: name, object: nil, queue: nil
            ) { [weak self] note in
                let info = note.userInfo ?? [:]
                let end = (info[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue ?? .zero
                let duration = info[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? -1
                let short = name.rawValue.replacingOccurrences(of: "UIKeyboard", with: "")
                MainActor.assumeIsolated { self?.heard(short, end: end, duration: duration) }
            })
        }
        runScript()
    }

    private func heard(_ name: String, end: CGRect, duration: Double) {
        log("\(name) top=\(end.minY) duration=\(duration)")
        guard name.hasPrefix("Will") else { return }
        if stall > 0 {
            guideTracker.stall = stall
            guideTracker.setNeedsLayout()
        }
        // A turn later the transaction is committed: what started when.
        DispatchQueue.main.async { [weak self] in
            guard let self, let composer else { return }
            log("starts guide=\(begin(of: guideTracker)) field=\(begin(of: composer.bar))")
        }
    }

    private func begin(of view: UIView) -> String {
        let starts = (view.layer.animationKeys() ?? []).compactMap { view.layer.animation(forKey: $0)?.beginTime }
        return starts.max().map { String(format: "%.1f", ($0 - origin) * 1000) } ?? "none"
    }

    private func log(_ text: String) {
        print(String(format: "[composer-probe] %8.1f ", (CACurrentMediaTime() - origin) * 1000) + text)
    }

    @objc private func step(_ link: CADisplayLink) {
        guard let composer, composer.isPresented, composer.host.window != nil else { return }
        let field = Self.drawn(composer.bar.field), guide = Self.drawn(guideTracker).minY
        log(String(
            format: "guide=%.1f field=%.1f…%.1f x=%.1f…%.1f gap=%.1f", guide, field.minY, field.maxY, field.minX,
            field.maxX, guide - field.maxY
        ))
    }

    /// Where `view` is drawn now, in its window.
    private static func drawn(_ view: UIView) -> CGRect {
        guard let window = view.window else { return .null }
        let layer = view.layer.presentation() ?? view.layer
        return layer.convert(layer.bounds, to: window.layer.presentation() ?? window.layer)
    }

    private func runScript() {
        guard !ranScript, let script = LaunchArgument.quickComposerProbe.value(in: ProcessInfo.processInfo.arguments)
        else { return }
        ranScript = true
        for step in script.split(separator: ",") {
            let parts = step.split(separator: "@")
            guard parts.count == 2, let number = Double(parts[1]) else { continue }
            let name = String(parts[0])
            switch name {
            case "stall": stall = number
            case "sticks": (guideTracker.backgroundColor, fieldStick.backgroundColor) = (.green, .magenta)
            default: DispatchQueue.main.asyncAfter(deadline: .now() + number / 1000) { [weak self] in self?.run(name) }
            }
        }
    }

    private func run(_ name: String) {
        guard let composer else { return }
        log("step \(name)")
        switch name {
        case "down": composer.debugTouchOutside()
        case "up": reopen?()
        case "panel": composer.bar.debugRowActionButton.sendActions(for: .primaryActionTriggered)
        case "line": composer.bar.draftText = "So good"
        case "long": composer.bar.draftText = QuickComposer.demoLongDraft
        default: break
        }
    }
}

/// A view whose next layout, in the commit, takes `stall` milliseconds.
private final class StallingView: UIView {
    var stall = 0.0

    override func layoutSubviews() {
        super.layoutSubviews()
        guard stall > 0 else { return }
        usleep(UInt32(stall * 1000))
        stall = 0
    }
}
#endif
