import CoreImage
import CoreModels
import DesignSystem
import MediaCore
import ThreadKit
import UIKit

/// The placeholder messages a channel's thread shows while the viewer can't
/// read it (#3053, the owner 2026-12-21): the thread itself, SHARP — the
/// channel's face, each message's "name · time", the day pills, the rows'
/// rhythm, the real row (`CommentRowView`) — and only each message's
/// content blurred: lines of filler words, a grey tile where a message would
/// carry a picture.
///
/// ⚠️ NEVER THE CHANNEL'S MESSAGES. Every row comes from its index alone
/// (`row(_:)`): its lines, its tile, its day and its time are fictitious, its
/// words drawn from `filler`. The channel's own name and face are the card's
/// anyway. There is no input for a message — a placeholder can't be built
/// from one — and the history is never read for this viewer
/// (`ConversationThreadDriver.historyHeld`).
enum ChannelVeilPlaceholders {
    struct Row: Equatable {
        /// Each content line's width, as a fraction of the text column.
        let lines: [CGFloat]
        /// A grey tile under the lines, where a message would carry a picture.
        let hasMedia: Bool
        /// Its day, counted back from today: fictitious.
        let daysAgo: Int
        /// Its time, in minutes after its day's midnight: fictitious.
        let minute: Int
        /// The first row of its day, under the day's pill.
        let opensDay: Bool
    }

    /// The rows drawn, oldest first. Enough to fill the tallest phone: the
    /// newest stand above the bottom bar, the oldest run under the top bar.
    static let count = 12
    /// How many rows each day holds, oldest day first: the last day's pill
    /// stands over the two newest rows, below the card.
    private static let rowsPerDay = [5, 5, 2]
    private static let widths: [[CGFloat]] = [[0.86, 0.52], [0.7], [0.94, 0.8, 0.34], [0.6], [0.78, 0.46]]

    /// The `index`th row, oldest first: from its index alone.
    static func row(_ index: Int) -> Row {
        var position = index
        var day = 0
        while day < rowsPerDay.count - 1, position >= rowsPerDay[day] {
            position -= rowsPerDay[day]
            day += 1
        }
        return Row(
            lines: widths[index % widths.count],
            hasMedia: index % 6 == 1,
            daysAgo: rowsPerDay.count - day,
            minute: 8 * 60 + 41 + day * 37 + position * 103,
            opensDay: position == 0
        )
    }

    /// The words the content lines are drawn with, blurred past reading.
    static let filler = [
        "the", "light", "this", "morning", "notes", "from", "a", "new", "roll", "of", "week", "and",
        "more", "soon", "here", "with", "back", "after", "first", "prints", "came", "out", "well",
    ]

    /// The words of a line at most `width` points wide at `font` (one word
    /// at least), starting at `seed`'s place in `filler`.
    static func words(fitting width: CGFloat, font: UIFont, seed: Int) -> String {
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        var line = filler[seed % filler.count]
        for index in (seed + 1)..<(seed + filler.count) {
            let next = "\(line) \(filler[index % filler.count])"
            guard (next as NSString).size(withAttributes: attributes).width <= width else { break }
            line = next
        }
        return line
    }

    static let mediaSize = CGSize(width: 180, height: 132)
}

/// The placeholder rows, newest at the bottom like the thread's, standing
/// on their bottom edge and running up to the top bar, where they fade out
/// as the stream does under its edge.
final class ChannelVeilPlaceholdersView: UIView {
    /// The room under the last row, as the stream's: its cell's gap and its
    /// bottom inset.
    static let bottomBreath: CGFloat = Spacing.lg + Spacing.md
    /// The fade at the top, under the top bar's edge.
    static let topFade: CGFloat = Spacing.xl
    private let stack = UIStackView()
    private let fade = CAGradientLayer()
    private var rows: [CommentRowView] = []
    private var contents: [ChannelVeilBlurredContent] = []
    private var pills: [(daysAgo: Int, pill: DayPillHeaderView)] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        isUserInteractionEnabled = false
        // Placeholders, not content: VoiceOver has nothing to read in them.
        accessibilityElementsHidden = true
        stack.axis = .vertical
        for index in 0..<ChannelVeilPlaceholders.count {
            let spec = ChannelVeilPlaceholders.row(index)
            if spec.opensDay {
                let pill = DayPillHeaderView()
                pills.append((spec.daysAgo, pill))
                stack.addArrangedSubview(pill)
            }
            let row = CommentRowView(installsContextMenu: false)
            row.variant = .message
            let content = ChannelVeilBlurredContent(row: spec, seed: index * 7)
            row.setBodyAccessory(content)
            rows.append(row)
            contents.append(content)
            stack.addArrangedSubview(row)
            stack.setCustomSpacing(Spacing.lg, after: row)
        }
        addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        // The thread's own insets (its list section's).
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Spacing.lg),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Spacing.lg),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Self.bottomBreath),
        ])
        fade.colors = [UIColor.clear.cgColor, UIColor.black.cgColor]
        layer.mask = fade
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fade.frame = bounds
        let end = bounds.height > 0 ? Self.topFade / bounds.height : 0
        fade.locations = [0, NSNumber(value: Double(end))]
        CATransaction.commit()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Every row as the channel's: its name and face, a fictitious time.
    func show(name: String, photoURL: URL?, pipeline: ImagePipeline?, now: Date = Date()) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        func day(_ daysAgo: Int) -> Date { calendar.date(byAdding: .day, value: -daysAgo, to: today) ?? today }
        for (daysAgo, pill) in pills { pill.configure(day: day(daysAgo)) }
        for (index, row) in rows.enumerated() {
            let spec = ChannelVeilPlaceholders.row(index)
            let time = day(spec.daysAgo).addingTimeInterval(TimeInterval(spec.minute * 60))
            row.configure(
                with: CommentDisplayModel(
                    id: "channel-placeholder-\(index)", authorID: ProfileID("channel-placeholder"),
                    authorName: name, metaText: TimeText.string(time, as: .clock, now: now), body: "",
                    avatarURL: photoURL
                ),
                imagePipeline: pipeline
            )
        }
    }

    #if DEBUG
    /// Every text the rows' labels show: the headers' names and times. Tests.
    var debugLabelTexts: [String] {
        func texts(in view: UIView) -> [String] {
            ((view as? UILabel)?.text.map { [$0] } ?? []) + view.subviews.flatMap(texts(in:))
        }
        return rows.flatMap(texts(in:))
    }
    /// Every line the contents drew, under their blur. Tests.
    var debugDrawnLines: [String] { contents.flatMap(\.drawnLines) }
    /// The day pills' words. Tests.
    var debugPillTitles: [String] { pills.compactMap(\.pill.title) }
    #endif
}

/// A placeholder message's content: its lines of filler words and its tile,
/// drawn once at its size and blurred past reading — what reads as a
/// message's lines without being any.
final class ChannelVeilBlurredContent: UIView {
    private let spec: ChannelVeilPlaceholders.Row
    private let seed: Int
    private let imageView = UIImageView()
    private var drawnKey: String?
    /// The lines drawn last, before the blur.
    private(set) var drawnLines: [String] = []

    /// How strong the blur is, in points: past reading, the lines still lines.
    static let blurRadius: CGFloat = 6
    private static let context = CIContext()

    init(row: ChannelVeilPlaceholders.Row, seed: Int) {
        spec = row
        self.seed = seed
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        addSubview(imageView)
        registerForTraitChanges(
            [UITraitUserInterfaceStyle.self, UITraitPreferredContentSizeCategory.self, UITraitDisplayScale.self]
        ) { (view: ChannelVeilBlurredContent, _: UITraitCollection) in
            view.drawnKey = nil
            view.invalidateIntrinsicContentSize()
            view.setNeedsLayout()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private var font: UIFont { .appFont(forTextStyle: .body, compatibleWith: traitCollection) }

    /// As tall as a message with as many lines, and its picture.
    override var intrinsicContentSize: CGSize {
        let lines = CGFloat(spec.lines.count) * ceil(font.lineHeight)
        let media = spec.hasMedia ? Spacing.xs + ChannelVeilPlaceholders.mediaSize.height : 0
        return CGSize(width: UIView.noIntrinsicMetric, height: lines + media)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let key = "\(bounds.size)-\(traitCollection.userInterfaceStyle.rawValue)-\(font.pointSize)"
        guard bounds.width > 0, bounds.height > 0, key != drawnKey else { return }
        drawnKey = key
        let pad = Self.blurRadius * 3
        imageView.frame = bounds.insetBy(dx: -pad, dy: -pad)
        imageView.image = draw(size: bounds.size, pad: pad)
    }

    /// The content at `size`, with `pad` of room around it for the blur.
    private func draw(size: CGSize, pad: CGFloat) -> UIImage? {
        let font = font
        let lineHeight = ceil(font.lineHeight)
        drawnLines = spec.lines.enumerated().map { line, fraction in
            ChannelVeilPlaceholders.words(fitting: size.width * fraction, font: font, seed: seed + line * 5)
        }
        let ink = UIColor.label.resolvedColor(with: traitCollection)
        let tile = UIColor.systemGray4.resolvedColor(with: traitCollection)
        let format = UIGraphicsImageRendererFormat(for: traitCollection)
        format.opaque = false
        let canvas = CGSize(width: size.width + pad * 2, height: size.height + pad * 2)
        let sharp = UIGraphicsImageRenderer(size: canvas, format: format).image { _ in
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink]
            for (line, words) in drawnLines.enumerated() {
                let origin = CGPoint(x: pad, y: pad + CGFloat(line) * lineHeight)
                (words as NSString).draw(at: origin, withAttributes: attributes)
            }
            guard spec.hasMedia else { return }
            let media = ChannelVeilPlaceholders.mediaSize
            let frame = CGRect(
                x: pad, y: pad + CGFloat(drawnLines.count) * lineHeight + Spacing.xs,
                width: min(media.width, size.width), height: media.height
            )
            tile.setFill()
            UIBezierPath(roundedRect: frame, cornerRadius: Surface.mediaCornerRadius).fill()
        }
        return Self.blurred(sharp, radius: Self.blurRadius * format.scale) ?? sharp
    }

    /// `image` under a Gaussian blur of `radius` pixels, at its own extent.
    private static func blurred(_ image: UIImage, radius: CGFloat) -> UIImage? {
        guard let source = image.cgImage else { return nil }
        let input = CIImage(cgImage: source)
        guard let filter = CIFilter(name: "CIGaussianBlur") else { return nil }
        filter.setValue(input, forKey: kCIInputImageKey)
        filter.setValue(radius, forKey: kCIInputRadiusKey)
        guard let output = filter.outputImage?.cropped(to: input.extent),
              let result = context.createCGImage(output, from: input.extent)
        else { return nil }
        return UIImage(cgImage: result, scale: image.scale, orientation: .up)
    }
}
