import CoreNavigation
import DesignSystem
import MediaPlayback
import UIKit

/// Where a sound starts under the film about to be shot (#3113): its waveform
/// under a fixed window, as in the editor (`MediaWaveformExcerptView`), heard from
/// each start the finger settles on.
@MainActor
final class CaptureSoundStartViewController: UIViewController {
    /// The film is not shot yet, so the window cannot be its length: a short
    /// clip's, and never so long that the sound has nowhere to move under it.
    static let windowSeconds: Double = 15

    static func window(under sound: Double) -> Double { min(windowSeconds, sound / 2) }

    private let song: VideoSoundtrack
    private let onHear: (Double) -> Void
    private let onDone: (Double) -> Void
    private let excerpt = MediaWaveformExcerptView()
    private let time = UILabel()
    private var reading: Task<Void, Never>?

    init(song: VideoSoundtrack, onHear: @escaping (Double) -> Void, onDone: @escaping (Double) -> Void) {
        self.song = song
        self.onHear = onHear
        self.onDone = onDone
        super.init(nibName: nil, bundle: nil)
        title = "Start of the sound"
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.closePresentation() }
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The sheet the camera presents: as tall as what it holds.
    func wrappedInSheet() -> UINavigationController {
        let navigation = UINavigationController(rootViewController: self)
        navigation.overrideUserInterfaceStyle = .dark
        if let sheet = navigation.adoptSheet() {
            sheet.detents = [.custom { [weak self] _ in self?.height ?? 200 }]
            sheet.prefersGrabberVisible = true
        }
        return navigation
    }

    /// The bar, the waveform and the time under it, at the author's text size.
    private var height: CGFloat {
        let line = time.font.map { ceil($0.lineHeight) } ?? 20
        return 64 + Spacing.lg + MediaWaveformExcerptView.height + Spacing.md + line + Spacing.xl
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        time.font = .appFont(forTextStyle: .subheadline)
        time.adjustsFontForContentSizeCategory = true
        time.textColor = .secondaryLabel
        time.textAlignment = .center
        let column = UIStackView(arrangedSubviews: [excerpt, time])
        column.axis = .vertical
        column.spacing = Spacing.md
        column.constrain(in: view) { _ in
            column.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: Spacing.lg)
            column.leadingAnchor.constraint(equalTo: view.leadingAnchor)
            column.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        }
        excerpt.onChange = { [weak self] seconds in self?.show(seconds) }
        excerpt.onSettle = { [weak self] seconds in
            self?.show(seconds)
            self?.onHear(seconds)
        }
        show(song.startSeconds)
        readSound()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        onHear(excerpt.startSeconds)
    }

    /// Swiped away or closed: what the finger settled on is the start.
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        reading?.cancel()
        onDone(excerpt.startSeconds)
    }

    private func readSound() {
        excerpt.configure(songSeconds: song.startSeconds + Self.windowSeconds, filmSeconds: Self.windowSeconds, start: song.startSeconds)
        reading = Task { [weak self, song] in
            guard let length = try? await VideoSoundtrack.vet(song.fileURL).get(), let self else { return }
            excerpt.configure(songSeconds: length, filmSeconds: Self.window(under: length), start: song.startSeconds)
            show(excerpt.startSeconds)
            guard let peaks = try? await AudioWaveform.peaks(of: song.fileURL), !Task.isCancelled else { return }
            excerpt.setPeaks(peaks, bucketSeconds: AudioWaveform.bucketSeconds)
        }
    }

    private func show(_ seconds: Double) {
        let whole = Int(seconds.rounded(.down))
        time.text = String(format: "Starts at %d:%02d", whole / 60, whole % 60)
    }

    #if DEBUG
    var debugExcerpt: MediaWaveformExcerptView { excerpt }
    var debugTime: String? { time.text }
    #endif
}
