import CoreModels
import DesignSystem
import MediaCore
import MediaPlayback
import MediaUI
import PostGrid
import UIKit

/// A post shared in a conversation (#2720), under its row and indented to
/// the row's text column, as a photo is (`ThreadMediaView`).
///
/// ```
/// media                       text                          unavailable
/// ┌──────────────────┐       ┌───────────────────────────┐  ┌──────────────────┐
/// │ (◉ wes 👥)        │       │ ◉ Wes Bramley             │  │ ⊘ Post unavailable│
/// │                  │       │   @wes · 28 May           │  └──────────────────┘
/// │      4:5         │       │ Weekend build log: …      │
/// │ ▶ 0:12      1/5  │       │ 🎙 0:42                    │
/// └──────────────────┘       └───────────────────────────┘
/// ```
///
/// - **Media:** the cover alone at its shape (4:5, or narrower down to
///   9:16), the author's chip over it, a video's ▶ and length.
/// - **A carousel:** a full rectangle of square tiles whose shape follows
///   the page count, the pages past it behind the last tile's "+N" (#2820,
///   `ThreadSharedGalleryView`); a tile opens the post at its page
///   (`onOpenPage`). An old message without its pages keeps the cover and
///   its "1/5" count. A held video plays here muted, on a loop, while the conversation
///   ranks it nearest the middle (#2742, `GridPlaybackCell`): the ▶ goes and
///   the length counts down.
/// - **Text:** a grey card — the author's line, five lines of the opening
///   (links, mentions and tags styled, not tappable), a voice's length. It
///   spans the whole text column, from the rows' text to their trailing
///   edge, whatever the excerpt's length: a card hugging its words would
///   read as a chat bubble, and a column of cards stays straight (#2778).
/// - **Unavailable:** a grey tile saying so; nothing of the post, no tap.
///
/// Every shape wears the app's rounded tile (#2673). A tap opens the post
/// (`onOpen`); the chip, the author (`onOpenAuthor`, #2594).
@MainActor
public final class ThreadSharedPostView: UIView {
    /// A media post's (and an unavailable tile's) width, a sent photo's: the
    /// bubble lines up with the conversation's pictures, and a wider cover
    /// would stand too tall. A text card has none: it spans the column.
    public static let width = ThreadMediaView.maxWidth
    /// A media post's shapes, width over height: 9:16 to 4:5. Anything wider
    /// is drawn at 4:5.
    public static let ratioRange: ClosedRange<CGFloat> = (9.0 / 16.0)...(4.0 / 5.0)
    /// The square whose corners the tile wears (`AvatarShape.path(in:cornerSide:)`).
    public static let tileCornerSide: CGFloat = 40
    static let excerptLines = 5
    static let chipAvatar: CGFloat = 20

    /// The post tapped: open it. Never for an unavailable one.
    public var onOpen: (() -> Void)?
    /// A carousel's tile tapped (#2820): open the post at that page, 0-based.
    public var onOpenPage: ((Int) -> Void)?
    /// The author's chip tapped: open their profile.
    public var onOpenAuthor: ((SharedPostPreview.Author) -> Void)?

    let frameView = UIView()
    private let tileMask = CAShapeLayer()
    /// A hairline round a media bubble (the owner 2026-12-05): a white clip on
    /// the conversation's white ground would have no edge. Drawn on the
    /// tile's own outline, above it, never in a text card (it has its ground).
    private let edge = CAShapeLayer()
    private static let edgeInk = UIColor.label.withAlphaComponent(0.1)
    private var barLeading: NSLayoutConstraint?
    private var ratioConstraint: NSLayoutConstraint?
    /// A media post's and an unavailable tile's fixed width (`width`).
    private var fixedWidth: NSLayoutConstraint?
    /// A text card's trailing edge, the messages' text's own (#2778).
    private var columnTrailing: NSLayoutConstraint?
    /// A gallery's: the column too, under its cap (#2820).
    private var galleryTrailing: NSLayoutConstraint?
    private var galleryCap: NSLayoutConstraint?
    private var post: SharedPost?
    /// The video's whole length, as the preview gives it.
    private var videoDuration: TimeInterval?

    // Media.
    let mediaBox = UIView()
    private let imageView = UIImageView()
    /// A carousel's grid (#2820), over the cover's place.
    let gallery = ThreadSharedGalleryView()
    /// The cover and the live surface over it (#2742): the grids' plumbing
    /// (`MediaSurface`), so the bubble plays through the app's one pool and
    /// the zoom carries its moving picture.
    lazy var media: MediaSurface = {
        let media = MediaSurface(cover: imageView, in: mediaBox, coverSize: .full)
        media.debugLabel = "chat-bubble"
        // Over the bubble's own cover: a gap before the clip's first drawn
        // frame shows the cover, not black (#2786).
        media.paintsOpaqueGround = false
        media.onCoverLoaded = { [weak self] in self?.onCoverLoaded?() }
        return media
    }()
    /// The playback's hooks (`GridPlaybackCell`): a cover landed, the bubble
    /// drew another post.
    public var onCoverLoaded: (() -> Void)?
    public var onReuse: (() -> Void)?
    private let chip = UIView()
    private let chipAvatar = AvatarView(diameter: ThreadSharedPostView.chipAvatar, size: .avatar)
    private let chipHandle = UILabel()
    private let chipFriend = UIImageView()
    private lazy var chipOpening = PersonOpening(on: chip)
    private let videoMark = UIStackView()
    private let playGlyph = UIImageView()
    private let videoLength = UILabel()
    private let pageMark = UILabel()
    private let pagePlate = UIView()

    // Text.
    private let card = UIStackView()
    private let cardAvatar = AvatarView(diameter: 32, size: .avatar)
    private let cardName = UILabel()
    private let cardMeta = UILabel()
    private let excerptLabel = UILabel()
    private let voiceRow = UIStackView()
    private let voiceLength = UILabel()
    private lazy var cardOpening = PersonOpening(on: cardAvatar)

    // Unavailable.
    private let unavailableRow = UIStackView()

    public init() {
        super.init(frame: .zero)
        frameView.translatesAutoresizingMaskIntoConstraints = false
        frameView.backgroundColor = Surface.cardOnPlainPage
        frameView.layer.mask = tileMask
        addSubview(frameView)
        buildMedia()
        buildCard()
        buildUnavailable()

        let leading = frameView.leadingAnchor.constraint(
            equalTo: leadingAnchor, constant: CommentRowView.avatarSize + CommentRowView.avatarGap
        )
        barLeading = leading
        edge.fillColor = nil
        layer.addSublayer(edge)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: Self, _: UITraitCollection) in
            view.edge.strokeColor = Self.edgeInk.resolvedColor(with: view.traitCollection).cgColor
        }
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: Self, _: UITraitCollection) in
            view.barLeading?.constant = CommentRowView.avatarSize(for: view.traitCollection) + CommentRowView.avatarGap
        }
        let width = frameView.widthAnchor.constraint(equalToConstant: Self.width)
        width.priority = .required - 1
        fixedWidth = width
        columnTrailing = frameView.trailingAnchor.constraint(equalTo: trailingAnchor)
        let galleryTrailing = frameView.trailingAnchor.constraint(equalTo: trailingAnchor)
        galleryTrailing.priority = .defaultHigh
        self.galleryTrailing = galleryTrailing
        galleryCap = frameView.widthAnchor.constraint(lessThanOrEqualToConstant: ThreadSharedGalleryLayout.maxWidth)
        NSLayoutConstraint.activate([
            leading, width,
            frameView.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            frameView.topAnchor.constraint(equalTo: topAnchor, constant: Spacing.xs),
            frameView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        frameView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
        frameView.isAccessibilityElement = true
        chipOpening.open = { [weak self] in self?.openAuthor() }
        cardOpening.open = { [weak self] in self?.openAuthor() }
        isHidden = true
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override public func layoutSubviews() {
        super.layoutSubviews()
        // A grid's tiles wear their own corners and edges: the cells it
        // leaves empty are the conversation's ground, never a frame.
        frameView.layer.mask = showsGallery ? nil : tileMask
        tileMask.frame = frameView.bounds
        tileMask.path = AvatarShape.roundedTile.path(in: frameView.bounds, cornerSide: Self.tileCornerSide).cgPath
        edge.frame = frameView.frame
        edge.path = tileMask.path
        edge.strokeColor = Self.edgeInk.resolvedColor(with: traitCollection).cgColor
        edge.lineWidth = 1 / max(traitCollection.displayScale, 1)
        edge.isHidden = post?.preview?.content.isMedia != true || frameView.alpha == 0 || showsGallery
        // Above the tile and whatever was added after it.
        layer.addSublayer(edge)
    }

    /// The post drawn (#2742): the conversation asks which bubbles hold a
    /// video.
    public var sharedPost: SharedPost? { post }

    // MARK: - The hero source (#2721)

    /// The media's picture as drawn now: the flight's first frame. Nil for a
    /// card, a tile, or a cover still loading.
    public var coverImage: UIImage? { coverImage(page: nil) }

    /// The picture standing for `page` as drawn now: a carousel's tile for
    /// it (#2820), or the cover. Nil for a card, a tile, or a picture still
    /// loading.
    public func coverImage(page: Int?) -> UIImage? {
        guard !isHidden, !mediaBox.isHidden else { return nil }
        guard showsGallery else { return imageView.image }
        return gallery.image(forPage: page ?? 0)
    }

    /// Whether a carousel draws its grid (#2820): its tiles are the flight's
    /// ends, one per page.
    public var showsGallery: Bool { !mediaBox.isHidden && !gallery.isHidden }

    /// Whether the grid shows `page` on a tile of its own; a page behind the
    /// last tile's veil does not, and a close from it dissolves (#2820).
    public func galleryShows(page: Int) -> Bool { gallery.shows(page: page) }

    /// Whether the grid has video tiles with preview sheets to play: a
    /// candidate for the conversation's live media (#2820).
    public var galleryHasSheets: Bool { showsGallery && gallery.hasSheets }

    /// The grid is (or is no longer) the conversation's live media: its
    /// video tiles play their sheets, or hold their frames.
    public func setGallerySheetsLive(_ live: Bool) { gallery.setSheetsLive(live) }

    /// The grid left the screen: its sheets go, back to the stills.
    public func unloadGallerySheets() { gallery.unloadSheets() }

    /// The media's frame in `space`: where the flight leaves from and lands.
    /// Nil when no media is drawn.
    public func mediaFrame(in space: UICoordinateSpace) -> CGRect? { mediaFrame(in: space, page: nil) }

    /// The frame standing for `page` in `space`: a carousel's tile for it,
    /// the veiled last past it (#2820), or the whole media.
    public func mediaFrame(in space: UICoordinateSpace, page: Int?) -> CGRect? {
        guard !isHidden, !mediaBox.isHidden, window != nil else { return nil }
        layoutIfNeeded()
        guard showsGallery else { return frameView.convert(frameView.bounds, to: space) }
        return gallery.tileFrame(forPage: page ?? 0, in: space)
    }

    /// Hides the media while the flight's card stands for it, and shows it
    /// again once the card has landed back. A configure shows it.
    public func setMediaConcealed(_ concealed: Bool) { setMediaConcealed(concealed, page: nil) }

    /// As `setMediaConcealed(_:)`, for a carousel's grid only `page`'s tile
    /// (#2820): the others stay in the conversation.
    public func setMediaConcealed(_ concealed: Bool, page: Int?) {
        guard showsGallery else {
            frameView.alpha = concealed ? 0 : 1
            edge.isHidden = concealed || post?.preview?.content.isMedia != true
            return
        }
        frameView.alpha = 1
        gallery.conceal(page: concealed ? page ?? 0 : nil)
    }

    /// The video's mark while it plays (#2742): the ▶ goes and the length
    /// counts down, as Instagram's DM previews do. Nil: the ▶ and the whole
    /// length, at rest.
    public func showRemaining(_ remaining: TimeInterval?) {
        playGlyph.isHidden = remaining != nil
        let length = remaining.map { max(0, $0) } ?? videoDuration
        videoLength.text = length.map(ThreadMediaView.durationText)
        videoLength.isHidden = length == nil
    }

    // MARK: - Configure

    /// Draws `post` (nil hides the view); a gallery's video tiles play their
    /// preview sheets from `previewSheets` (#2820).
    public func configure(
        _ post: SharedPost?, pipeline: ImagePipeline?, previewSheets: (any AnimatedIconProviding)? = nil
    ) {
        defer { setNeedsLayout() }  // the edge follows the kind drawn
        // Another post (or none): whoever lent this bubble a player takes it
        // back, or the next post's cover would wear the last one's clip.
        if post?.preview?.postID != self.post?.preview?.postID {
            endPlaybackForReuse()
            gallery.unloadSheets()
        }
        self.post = post
        setMediaConcealed(false)
        guard let post else {
            isHidden = true
            media.reset()
            return
        }
        isHidden = false
        switch post {
        case .unavailable:
            show(unavailableRow)
            media.reset()
        case .available(let preview):
            switch preview.content {
            case .media(let media):
                configureMedia(media, author: preview.author, pipeline: pipeline, previewSheets: previewSheets)
            case .text(let text): configureCard(text, preview: preview, pipeline: pipeline)
            }
        }
        frameView.accessibilityLabel = Self.accessibilityLabel(for: post)
        frameView.accessibilityTraits = post.preview == nil ? .staticText : .button
        frameView.accessibilityHint = post.preview == nil ? nil : "Double-tap to open the post."
        chip.accessibilityLabel = post.preview.map { "\($0.author.displayName)'s profile" }
        // A grid reads the chip, then each tile in order (#2820).
        accessibilityElements = showsGallery ? [chip] + gallery.accessibilityTiles
            : post.preview?.content.isMedia == true ? [frameView, chip] : [frameView]
        setNeedsLayout()
    }

    private func configureMedia(
        _ media: SharedPostPreview.Media, author: SharedPostPreview.Author, pipeline: ImagePipeline?,
        previewSheets: (any AnimatedIconProviding)?
    ) {
        show(mediaBox)
        // One letter: a 20 pt disc holds no more (the share sheet's quick targets').
        chipAvatar.setMonogram(
            MonogramAvatarView.monogram(name: author.displayName, handle: author.handle, maxLetters: 1)
        )
        chipAvatar.setPicture(author.avatarURL, pipeline: pipeline)
        chipHandle.text = author.handle
        chipFriend.isHidden = !author.isFriend
        if configureGallery(media, pipeline: pipeline, previewSheets: previewSheets) { return }
        setRatio(Self.clampedRatio(width: media.pixelWidth, height: media.pixelHeight))
        videoMark.isHidden = media.kind != .video
        videoDuration = media.duration
        showRemaining(nil)
        pagePlate.isHidden = media.kind != .carousel || media.pageCount < 2
        pageMark.text = "1/\(media.pageCount)"
        guard let url = media.coverURL else { return self.media.reset() }
        self.media.loadCover(url, pipeline: pipeline, item: url)
    }

    /// A carousel whose pages are known draws its grid (#2820): true when it
    /// does. Anything else hides it and draws the cover.
    private func configureGallery(
        _ media: SharedPostPreview.Media, pipeline: ImagePipeline?, previewSheets: (any AnimatedIconProviding)?
    ) -> Bool {
        guard media.kind == .carousel, media.pages.count >= 2 else {
            gallery.isHidden = true
            gallery.reset()
            imageView.isHidden = false
            frameView.backgroundColor = Surface.cardOnPlainPage
            return false
        }
        gallery.isHidden = false
        imageView.isHidden = true
        frameView.backgroundColor = .clear
        self.media.reset()
        videoMark.isHidden = true
        videoDuration = nil
        // The grid already says how many pages there are: no "1/5".
        pagePlate.isHidden = true
        gallery.configure(
            pages: media.pages, pageCount: media.pageCount, pipeline: pipeline, previewSheets: previewSheets
        )
        // The column's width, capped (the owner, 2026-12-10: too small at a
        // photo's 240 pt), and exactly its rows' height at that width.
        fixedWidth?.isActive = false
        galleryTrailing?.isActive = true
        galleryCap?.isActive = true
        let line = ThreadSharedGalleryLayout.heightLine(pages: max(media.pageCount, media.pages.count))
        ratioConstraint?.isActive = false
        let height = mediaBox.heightAnchor.constraint(
            equalTo: mediaBox.widthAnchor, multiplier: line.multiplier, constant: line.constant
        )
        height.isActive = true
        ratioConstraint = height
        return true
    }

    private func configureCard(_ text: SharedPostPreview.Text, preview: SharedPostPreview, pipeline: ImagePipeline?) {
        show(card)
        media.reset()
        let author = preview.author
        cardAvatar.setMonogram(MonogramAvatarView.monogram(name: author.displayName, handle: author.handle))
        cardAvatar.setPicture(author.avatarURL, pipeline: pipeline)
        cardName.text = author.displayName
        cardMeta.text = Self.metaLine(handle: author.handle, publishedAt: preview.publishedAt)
        let excerpt = NSMutableAttributedString(string: text.excerpt, attributes: [
            .font: UIFont.appFont(forTextStyle: .subheadline), .foregroundColor: UIColor.label,
        ])
        excerpt.applyTextEntityStyle(.link)
        excerptLabel.attributedText = excerpt
        excerptLabel.isHidden = text.excerpt.isEmpty
        voiceRow.isHidden = !text.hasVoice
        voiceLength.text = text.voiceDuration.map(ThreadMediaView.durationText)
    }

    private func show(_ content: UIView) {
        for view in [mediaBox, card, unavailableRow] as [UIView] {
            view.isHidden = view !== content
        }
        if content !== mediaBox {
            gallery.isHidden = true
            frameView.backgroundColor = Surface.cardOnPlainPage
        }
        ratioConstraint?.isActive = content === mediaBox
        // A text card spans the column; the others keep a photo's width (a
        // gallery takes the column again, `configureGallery`).
        galleryTrailing?.isActive = false
        galleryCap?.isActive = false
        fixedWidth?.isActive = content !== card
        columnTrailing?.isActive = content === card
    }

    private func setRatio(_ ratio: CGFloat) {
        ratioConstraint?.isActive = false
        let constraint = mediaBox.heightAnchor.constraint(equalTo: mediaBox.widthAnchor, multiplier: 1 / ratio)
        constraint.isActive = true
        ratioConstraint = constraint
    }

    @objc private func tapped(_ recognizer: UITapGestureRecognizer? = nil) {
        guard post?.preview != nil else { return }
        guard showsGallery else {
            onOpen?()
            return
        }
        // A tile opens its page; the ground between and around them, nothing.
        guard let recognizer, let page = gallery.page(at: recognizer.location(in: gallery)) else { return }
        onOpenPage?(page)
    }

    private func openAuthor() {
        guard let author = post?.preview?.author else { return }
        onOpenAuthor?(author)
    }

    // MARK: - Words

    /// The media's shape, width over height, clamped to `ratioRange`; an
    /// unknown size is drawn at 4:5.
    public static func clampedRatio(width: Int, height: Int) -> CGFloat {
        guard width > 0, height > 0 else { return ratioRange.upperBound }
        let ratio = CGFloat(width) / CGFloat(height)
        return min(max(ratio, ratioRange.lowerBound), ratioRange.upperBound)
    }

    /// "@wes · 28 May", or the handle alone with no date.
    static func metaLine(handle: String, publishedAt: Date?) -> String {
        let handle = handle.hasPrefix("@") ? handle : "@" + handle
        guard let publishedAt else { return handle }
        return handle + " · " + dayFormatter.string(from: publishedAt)
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("dMMM")
        return formatter
    }()

    private static let spokenLength: DateComponentsFormatter = {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.allowedUnits = [.minute, .second]
        return formatter
    }()

    /// What VoiceOver reads (#2720): "Post by Wes Bramley, video, 12
    /// seconds", "Post by Wes Bramley: Weekend build log…", "Post
    /// unavailable".
    public static func accessibilityLabel(for post: SharedPost) -> String {
        guard let preview = post.preview else { return "Post unavailable" }
        let byline = "Post by \(preview.author.displayName)"
        switch preview.content {
        case .media(let media):
            switch media.kind {
            case .photo:
                return byline + ", photo"
            case .video:
                let length = media.duration.flatMap { spokenLength.string(from: $0.rounded()) }
                return [byline, "video", length].compactMap { $0 }.joined(separator: ", ")
            case .carousel:
                return byline + ", \(media.pageCount) items"
            }
        case .text(let text):
            var words = byline + ": " + text.excerpt
            if text.hasVoice {
                let length = text.voiceDuration.flatMap { spokenLength.string(from: $0.rounded()) }
                words += [", voice", length].compactMap { $0 }.joined(separator: ", ")
            }
            return words
        }
    }
}

// MARK: - Building

private extension ThreadSharedPostView {
    func buildMedia() {
        mediaBox.translatesAutoresizingMaskIntoConstraints = false
        mediaBox.isUserInteractionEnabled = true
        frameView.addSubview(mediaBox)
        mediaBox.pin(to: frameView)
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.backgroundColor = Surface.mediaGround
        // ⚠️ As a photo's: the picture's pixel size must not decide the
        // bubble's.
        for axis in [NSLayoutConstraint.Axis.horizontal, .vertical] {
            imageView.setContentCompressionResistancePriority(.defaultLow, for: axis)
            imageView.setContentHuggingPriority(.defaultLow, for: axis)
        }
        imageView.translatesAutoresizingMaskIntoConstraints = false
        mediaBox.addSubview(imageView)
        imageView.pin(to: mediaBox)
        gallery.translatesAutoresizingMaskIntoConstraints = false
        gallery.isHidden = true
        gallery.onOpenPage = { [weak self] page in self?.onOpenPage?(page) }
        mediaBox.addSubview(gallery)
        gallery.pin(to: mediaBox)

        // The author's chip: a soft dark plate, so it reads on any picture.
        chip.backgroundColor = UIColor.black.withAlphaComponent(0.38)
        chip.layer.cornerRadius = 14
        chip.layer.cornerCurve = .continuous
        chip.isAccessibilityElement = true
        chip.accessibilityTraits = .button
        chipHandle.font = .scaledFont(forTextStyle: .caption1, weight: .semibold)
        chipHandle.textColor = .white
        chipHandle.lineBreakMode = .byTruncatingTail
        chipFriend.image = AppSymbol.friends.image(role: .overMedia, UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold))?
            .withTintColor(.white, renderingMode: .alwaysOriginal)
        chipFriend.contentMode = .center
        chipFriend.setContentHuggingPriority(.required, for: .horizontal)
        let chipRow = UIStackView(arrangedSubviews: [chipAvatar, chipHandle, chipFriend])
        chipRow.axis = .horizontal
        chipRow.alignment = .center
        chipRow.spacing = Spacing.xs
        chipRow.isUserInteractionEnabled = false
        chipRow.translatesAutoresizingMaskIntoConstraints = false
        chip.addSubview(chipRow)

        playGlyph.image = AppSymbol.play.image(UIImage.SymbolConfiguration(pointSize: 11, weight: .bold))?
            .withTintColor(.white, renderingMode: .alwaysOriginal)
        videoLength.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        videoLength.textColor = .white
        for view in [playGlyph, videoLength] as [UIView] { videoMark.addArrangedSubview(view) }
        videoMark.axis = .horizontal
        videoMark.alignment = .center
        videoMark.spacing = 4
        videoMark.layer.shadowColor = UIColor.black.cgColor
        videoMark.layer.shadowOpacity = 0.35
        videoMark.layer.shadowRadius = 2
        videoMark.layer.shadowOffset = CGSize(width: 0, height: 1)

        pageMark.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        pageMark.textColor = .white
        pagePlate.backgroundColor = UIColor.black.withAlphaComponent(0.38)
        pagePlate.layer.cornerRadius = 10
        pagePlate.layer.cornerCurve = .continuous
        pageMark.translatesAutoresizingMaskIntoConstraints = false
        pagePlate.addSubview(pageMark)

        for view in [chip, videoMark, pagePlate] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            mediaBox.addSubview(view)
        }
        videoMark.isUserInteractionEnabled = false
        pagePlate.isUserInteractionEnabled = false
        NSLayoutConstraint.activate([
            chip.leadingAnchor.constraint(equalTo: mediaBox.leadingAnchor, constant: Spacing.sm),
            chip.topAnchor.constraint(equalTo: mediaBox.topAnchor, constant: Spacing.sm),
            chip.trailingAnchor.constraint(lessThanOrEqualTo: mediaBox.trailingAnchor, constant: -Spacing.sm),
            chipRow.leadingAnchor.constraint(equalTo: chip.leadingAnchor, constant: 4),
            chipRow.trailingAnchor.constraint(equalTo: chip.trailingAnchor, constant: -Spacing.sm),
            chipRow.topAnchor.constraint(equalTo: chip.topAnchor, constant: 4),
            chipRow.bottomAnchor.constraint(equalTo: chip.bottomAnchor, constant: -4),
            chipAvatar.widthAnchor.constraint(equalToConstant: Self.chipAvatar),
            chipAvatar.heightAnchor.constraint(equalToConstant: Self.chipAvatar),
            videoMark.leadingAnchor.constraint(equalTo: mediaBox.leadingAnchor, constant: Spacing.sm),
            videoMark.bottomAnchor.constraint(equalTo: mediaBox.bottomAnchor, constant: -Spacing.sm),
            pagePlate.trailingAnchor.constraint(equalTo: mediaBox.trailingAnchor, constant: -Spacing.sm),
            pagePlate.bottomAnchor.constraint(equalTo: mediaBox.bottomAnchor, constant: -Spacing.sm),
            pageMark.leadingAnchor.constraint(equalTo: pagePlate.leadingAnchor, constant: Spacing.sm),
            pageMark.trailingAnchor.constraint(equalTo: pagePlate.trailingAnchor, constant: -Spacing.sm),
            pageMark.topAnchor.constraint(equalTo: pagePlate.topAnchor, constant: 3),
            pageMark.bottomAnchor.constraint(equalTo: pagePlate.bottomAnchor, constant: -3),
        ])
    }

    func buildCard() {
        cardName.font = .scaledFont(forTextStyle: .subheadline, weight: .semibold)
        cardName.textColor = .label
        cardMeta.font = .appFont(forTextStyle: .caption1)
        cardMeta.textColor = .secondaryLabel
        for label in [cardName, cardMeta, excerptLabel, voiceLength] {
            label.adjustsFontForContentSizeCategory = true
            label.lineBreakMode = .byTruncatingTail
        }
        excerptLabel.numberOfLines = Self.excerptLines
        let names = UIStackView(arrangedSubviews: [cardName, cardMeta])
        names.axis = .vertical
        names.spacing = 1
        let authorLine = UIStackView(arrangedSubviews: [cardAvatar, names])
        authorLine.axis = .horizontal
        authorLine.alignment = .center
        authorLine.spacing = Spacing.sm

        let mic = UIImageView(image: AppSymbol.mic.image(role: .mark, UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold))?
            .withTintColor(.secondaryLabel, renderingMode: .alwaysOriginal))
        mic.setContentHuggingPriority(.required, for: .horizontal)
        voiceLength.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        voiceLength.textColor = .secondaryLabel
        for view in [mic, voiceLength] as [UIView] { voiceRow.addArrangedSubview(view) }
        voiceRow.axis = .horizontal
        voiceRow.spacing = Spacing.xs
        voiceRow.alignment = .center

        for view in [authorLine, excerptLabel, voiceRow] as [UIView] { card.addArrangedSubview(view) }
        card.axis = .vertical
        card.alignment = .leading
        card.spacing = Spacing.sm
        card.isLayoutMarginsRelativeArrangement = true
        // ⚠️ Never the safe area's: the conversation scrolls the card under
        // its bars, and the margins would grow there (#2892).
        card.insetsLayoutMarginsFromSafeArea = false
        card.directionalLayoutMargins = NSDirectionalEdgeInsets(
            top: Spacing.md, leading: Spacing.md, bottom: Spacing.md, trailing: Spacing.md
        )
        card.translatesAutoresizingMaskIntoConstraints = false
        frameView.addSubview(card)
        card.pin(to: frameView)
        NSLayoutConstraint.activate([
            cardAvatar.widthAnchor.constraint(equalToConstant: 32),
            cardAvatar.heightAnchor.constraint(equalToConstant: 32),
        ])
    }

    func buildUnavailable() {
        // A blocked channel card's glyph (`ChannelEmbedCopy`): nothing of
        // the post, whatever kept it away.
        let glyph = UIImageView(image: UIImage.symbol(
            named: AppSymbol.emptyFrame.name(role: .mark), configuration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        )?.withTintColor(.tertiaryLabel, renderingMode: .alwaysOriginal))
        glyph.setContentHuggingPriority(.required, for: .horizontal)
        let label = UILabel()
        label.text = "Post unavailable"
        label.font = .appFont(forTextStyle: .subheadline)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .secondaryLabel
        for view in [glyph, label] as [UIView] { unavailableRow.addArrangedSubview(view) }
        unavailableRow.axis = .horizontal
        unavailableRow.alignment = .center
        unavailableRow.spacing = Spacing.sm
        unavailableRow.isLayoutMarginsRelativeArrangement = true
        unavailableRow.insetsLayoutMarginsFromSafeArea = false
        unavailableRow.directionalLayoutMargins = NSDirectionalEdgeInsets(
            top: Spacing.lg, leading: Spacing.md, bottom: Spacing.lg, trailing: Spacing.md
        )
        unavailableRow.translatesAutoresizingMaskIntoConstraints = false
        frameView.addSubview(unavailableRow)
        unavailableRow.pin(to: frameView)
    }
}

private extension SharedPostPreview.Content {
    var isMedia: Bool {
        if case .media = self { true } else { false }
    }
}

#if DEBUG
public extension ThreadSharedPostView {
    var debugFrameSize: CGSize { frameView.bounds.size }
    /// The tile's frame in the view: where it starts and ends in the row.
    var debugFrameInView: CGRect { frameView.frame }
    /// Which shape is drawn: "media", "text" or "unavailable".
    var debugShape: String? {
        isHidden ? nil : !mediaBox.isHidden ? "media" : !card.isHidden ? "text" : "unavailable"
    }
    var debugShowsVideoMark: Bool { !mediaBox.isHidden && !videoMark.isHidden }
    /// The ▶ beside the length: gone while the bubble plays (#2742).
    var debugShowsPlayGlyph: Bool { debugShowsVideoMark && !playGlyph.isHidden }
    var debugVideoLength: String? { videoLength.isHidden ? nil : videoLength.text }
    var debugPageMark: String? { pagePlate.isHidden ? nil : pageMark.text }
    /// The grid's tiles, in order (#2820); empty when it draws the cover.
    var debugGalleryTileFrames: [CGRect] { showsGallery ? gallery.debugTileFrames : [] }
    var debugGalleryVeil: String? { showsGallery ? gallery.debugVeil : nil }
    var debugGalleryVideoTiles: [Int] { showsGallery ? gallery.debugVideoTiles : [] }
    var debugGalleryConcealedTile: Int? { gallery.debugConcealedTile }
    var debugGallerySheetsLive: Bool { gallery.debugSheetsLive }
    var debugAccessibilityElements: [Any] { accessibilityElements ?? [] }
    /// Taps tile `page` as a finger would.
    func debugTapGallery(page: Int) {
        guard showsGallery else { return }
        layoutIfNeeded()
        guard let frame = gallery.tileFrame(forPage: page, in: gallery),
              let found = gallery.page(at: CGPoint(x: frame.midX, y: frame.midY)) else { return }
        onOpenPage?(found)
    }
    var debugShowsFriend: Bool { !chipFriend.isHidden }
    var debugExcerptLines: Int { excerptLabel.numberOfLines }
    var debugMetaLine: String? { cardMeta.text }
    var debugVoiceLength: String? { voiceRow.isHidden ? nil : voiceLength.text }
    var debugAccessibilityLabel: String? { frameView.accessibilityLabel }
    func debugTapChip() { chipOpening.debugTap() }
    func debugTap() { tapped() }
    /// Whether the flight's card stands for the media (#2721).
    var debugIsConcealed: Bool { frameView.alpha == 0 }
}
#endif
