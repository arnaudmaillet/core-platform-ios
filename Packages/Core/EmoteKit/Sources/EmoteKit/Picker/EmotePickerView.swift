import DesignSystem
import MediaCore
import MediaUI
import UIKit

/// The emote panel that takes the keyboard's place: every emote in sections,
/// Recent first, a section bar to jump between them, search, and delete.
///
/// It is an `inputView`, so the system slides it in and out exactly where the
/// keyboard was, and a composer pinned to the keyboard follows it for free.
///
/// ## Our emotes, not the system's
///
/// Every tile is the emote's OWN art — the house stickers, the map's GIF
/// emotes and the Noto animations alike — never the system emoji glyph it
/// stands in for (that shows only until the art lands). Recent, then the
/// house emotes, then Noto's sections: together exactly `EmoteCatalog.all`,
/// each section in catalogue order. As in the conversation strip
/// (`EmoteStripView`), every DISPLAYED tile asks for its art and gives it
/// back when it is scrolled off, so the panel holds one screen of sheets; a
/// sheet is baked once per install and read from disk after that.
///
/// ## What plays: every tile, for as long as it shows
///
/// The displayed tiles loop from the moment they show, at rest too (#731),
/// within the tile slot budget (`EmoteScrollPlayback.playsAtRest`). Their
/// motion is the keyboard's content, not decoration (#926): idle calm (#650)
/// does not rest them, and Reduce Motion, Low Power Mode,
/// Animate Emojis off or overheating still them (`EmoteMotion.keyboardPolicy`).
/// A change of any of those re-dresses the tiles on screen at once.
///
/// ⚠️ **NO SEARCH FIELD IN THE PANEL.** A text field inside an `inputView`
/// cannot be typed into: focusing it takes the first responder away from the
/// composer, which takes its input view — the panel, and the field with it —
/// off the screen. Search is the `:query` typed in the composer itself
/// (`EmoteKeyboard`'s suggestion strip); the panel's magnifier switches back
/// to the keyboard and starts one.
///
/// ## Outside the keyboard
///
/// The same panel embeds in another container (`init(engine:embedding:)`,
/// #3078: the reaction rail's card): no text field, so no delete key and no
/// magnifier; its grid cut as the embedding says, and a first section of its
/// own before the catalogue's (`EmotePickerView+Embedded`). As a keyboard it
/// is unchanged.
@MainActor
public final class EmotePickerView: UIInputView {
    /// The floating section bar: height, and its inset from the panel's
    /// safe-area edges.
    static let barHeight: CGFloat = 44
    static let barInset = NSDirectionalEdgeInsets(top: 0, leading: 12, bottom: 4, trailing: 12)
    /// Daylight between the last row, scrolled to its end, and the bar.
    static let barClearance: CGFloat = 8

    /// An emote was tapped.
    public var onSelect: ((Emote) -> Void)?
    /// An emote was tapped, and where: the reaction panel's pop (#3078).
    var onPick: ((Emote, IndexPath) -> Void)?
    /// Embedded: the grid pulled past its end, at `pullEdge` (iOS sheet
    /// manners, #3078). Nil as a keyboard.
    var onPullPastEnd: (() -> Void)?
    var pullEdge: EmotePanelEdge = .top
    /// Nil as a keyboard; outside it, how the panel differs.
    let embedding: EmotePanelEmbedding?
    /// The embedding's first section: a post's reactions with their counts.
    var leading: [ReactionRailItem] = []
    /// What the viewer gave the post, on the tiles of every section (#3216).
    var given = ViewerReactions.none
    /// What VoiceOver may do with an emote besides its tap (#3216).
    var repeatActions: ((Emote) -> [UIAccessibilityCustomAction])?
    /// The magnifier: back to the keyboard, with a search started.
    var onSearch: (() -> Void)?
    /// Delete, as the keyboard's key does it.
    var onBackspace: (() -> Void)?

    let engine: EmoteEngine
    private let heights: EmoteKeyboardHeight
    /// The height the panel asks for: the system keyboard's (see
    /// `matchKeyboardHeight(in:)`).
    private(set) var panelHeight: CGFloat
    /// The screen width `panelHeight` was chosen for — a rotation re-asks.
    private var matchedScreenWidth: CGFloat = 0
    /// Written here and by the embedding's reload (`+Embedded`).
    var sections: [EmoteComposing.Section] = []
    let collectionView: UICollectionView
    /// See "What plays".
    private let playback: EmoteScrollPlayback
    /// From a drag's start to the end of its glide.
    var isScrolling: Bool { playback.isScrolling }
    /// The scroll playback, for tests that drive a scroll by hand (#621).
    var scrollPlaybackForTesting: EmoteScrollPlayback { playback }
    /// The section bar's glass, FLOATING over the grid: the grid is the
    /// panel's whole height and scrolls under it, the way the app's other
    /// bars float over their content. Glass, never an opaque slab. The
    /// effect is set on window attach: materialising one in `init` contacts
    /// the render server (and stalls headless CI simulators).
    let sectionBarGlass = UIVisualEffectView(effect: nil)
    private let sectionBar = UIStackView()
    /// The bar's icons outside the keyboard, in a row that scrolls.
    let sectionStrip = EmoteSectionStrip()
    /// Whether the embedding's bar shows (`showBar`).
    var showsBar = false
    private(set) var sectionButtons: [UIButton] = []
    private let searchButton = UIButton(type: .system)
    private let deleteButton = UIButton(type: .system)
    private var deleteTimer: Timer?

    init(engine: EmoteEngine, heights: EmoteKeyboardHeight = .shared, embedding: EmotePanelEmbedding? = nil) {
        self.engine = engine
        self.heights = heights
        self.embedding = embedding
        // A placeholder: `matchKeyboardHeight(in:)` states the real height
        // before the panel is ever handed to the system.
        panelHeight = EmoteKeyboardHeight.defaultHeight(
            screenSize: CGSize(width: 402, height: 874), bottomInset: 34
        )
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: Self.makeLayout())
        playback = EmoteScrollPlayback(collectionView: collectionView)
        // The keyboard's emotes loop from the moment they show (#731), within
        // the slot budget — the owner's call over #559's still-at-rest rule,
        // which the strip and the feed's rail keep.
        playback.playsAtRest = true
        super.init(
            frame: CGRect(x: 0, y: 0, width: 0, height: panelHeight),
            inputViewStyle: embedding == nil ? .keyboard : .default
        )
        // Sized by `intrinsicContentSize` — the keyboard's height — so a
        // change (a rotation) resizes the panel in place.
        allowsSelfSizing = true
        autoresizingMask = [.flexibleWidth]

        collectionView.backgroundColor = .clear
        collectionView.register(EmoteTileCell.self, forCellWithReuseIdentifier: EmoteTileCell.reuseID)
        collectionView.register(
            EmoteSectionHeader.self,
            forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader,
            withReuseIdentifier: EmoteSectionHeader.reuseID
        )
        collectionView.dataSource = self
        collectionView.delegate = self
        if let embedding { adopt(embedding) }
        // Selector observers are dropped with the panel: nothing to remove.
        for name in EmoteMotion.keyboardPolicyNotifications {
            NotificationCenter.default.addObserver(
                self, selector: #selector(keyboardPolicyMayHaveChanged), name: name, object: nil
            )
        }
        collectionView.showsVerticalScrollIndicator = false
        // Off: a prefetched cell is dequeued but not shown, and would start a
        // bake for a tile nobody sees.
        collectionView.isPrefetchingEnabled = false
        // The insets are the bar's, stated in `layoutSubviews`; the safe
        // area's bottom is under the bar already.
        collectionView.contentInsetAdjustmentBehavior = .never
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(collectionView)

        let symbol = UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)
        searchButton.setImage(AppSymbol.search.image(symbol), for: .normal)
        searchButton.accessibilityLabel = "Search emotes"
        searchButton.tintColor = .secondaryLabel
        deleteButton.tintColor = .secondaryLabel
        searchButton.addAction(UIAction { [weak self] _ in self?.onSearch?() }, for: .primaryActionTriggered)
        deleteButton.setImage(AppSymbol.backspace.image(role: .control, symbol), for: .normal)
        deleteButton.accessibilityLabel = "Delete"
        deleteButton.addAction(UIAction { [weak self] _ in self?.deleteTapped() }, for: .touchDown)
        deleteButton.addAction(UIAction { [weak self] _ in self?.stopRepeatingDelete() },
                               for: [.touchUpInside, .touchUpOutside, .touchCancel])

        sectionBar.axis = .horizontal
        sectionBar.distribution = .equalSpacing
        sectionBar.alignment = .center
        sectionBar.translatesAutoresizingMaskIntoConstraints = false
        sectionBarGlass.cornerConfiguration = .capsule()
        sectionBarGlass.clipsToBounds = true
        sectionBarGlass.translatesAutoresizingMaskIntoConstraints = false
        if embedding == nil { sectionBarGlass.contentView.addSubview(sectionBar) }
        addSubview(sectionBarGlass)
        // The grid is the whole panel, top to bottom.
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: topAnchor),
            collectionView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        if let embedding {
            installSectionStrip(embedding)
            return
        }

        let guide = safeAreaLayoutGuide
        let inset = Self.barInset
        NSLayoutConstraint.activate([
            collectionView.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            sectionBarGlass.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: inset.leading),
            sectionBarGlass.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -inset.trailing),
            sectionBarGlass.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -inset.bottom),
            sectionBarGlass.heightAnchor.constraint(equalToConstant: Self.barHeight),
            sectionBar.leadingAnchor.constraint(equalTo: sectionBarGlass.contentView.leadingAnchor, constant: 10),
            sectionBar.trailingAnchor.constraint(equalTo: sectionBarGlass.contentView.trailingAnchor, constant: -10),
            sectionBar.topAnchor.constraint(equalTo: sectionBarGlass.contentView.topAnchor),
            sectionBar.bottomAnchor.constraint(equalTo: sectionBarGlass.contentView.bottomAnchor)
        ])
    }

    // MARK: - Motion

    /// The policy the tiles on screen were dressed under, to act only on a
    /// change.
    private var dressedPolicy: AnimatedIconView.MotionPolicy?

    /// ⚠️ NONISOLATED: the power-state notification is posted off the main
    /// thread, and a main-actor selector would trap on the isolation check.
    @objc nonisolated private func keyboardPolicyMayHaveChanged() {
        Task { @MainActor [weak self] in self?.redressIfPolicyChanged() }
    }

    /// Re-dresses the displayed tiles when the keyboard's policy changed: Low
    /// Power or Reduce Motion turned on stills them now, turned off plays them
    /// again. Nothing else on screen is touched.
    func redressIfPolicyChanged() {
        // Off screen the tiles hold nothing, and dress themselves afresh
        // when the panel comes back (`EmoteTileView.didMoveToWindow`).
        guard window != nil else {
            dressedPolicy = nil
            return
        }
        let policy = EmoteMotion.keyboardPolicy
        guard policy != dressedPolicy else { return }
        dressedPolicy = policy
        for indexPath in collectionView.indexPathsForVisibleItems {
            guard let cell = collectionView.cellForItem(at: indexPath) as? EmoteTileCell,
                  indexPath.section < sections.count,
                  indexPath.item < sections[indexPath.section].emotes.count else { continue }
            configure(cell, at: indexPath)
        }
    }

    private func configure(_ cell: EmoteTileCell, at indexPath: IndexPath) {
        cell.configure(
            sections[indexPath.section].emotes[indexPath.item], engine: engine,
            prefersAnimation: true, playing: playback.dressesPlaying, asContent: true
        )
        cell.showGiven(given, animated: false)
        if let repeatActions, let emote = cell.tile.emote { cell.repeatActions = { repeatActions(emote) } }
    }

    // MARK: - Height

    override public var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: panelHeight)
    }

    /// Takes the height of the system keyboard on `window`'s screen — the
    /// one this panel is about to replace. Called before every swap.
    func matchKeyboardHeight(in window: UIWindow?) {
        guard let window else { return }
        let screen = window.screen.bounds.size
        matchedScreenWidth = screen.width
        setPanelHeight(heights.height(screenSize: screen, bottomInset: window.safeAreaInsets.bottom))
    }

    private func setPanelHeight(_ height: CGFloat) {
        guard height != panelHeight else { return }
        panelHeight = height
        frame.size.height = height
        invalidateIntrinsicContentSize()
    }

    override public func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { playback.stop() }
        // Outside the keyboard, the bar comes when it is told (`showBar`).
        guard window != nil, embedding == nil, sectionBarGlass.effect == nil else { return }
        // Interactive (#730): the section bar is a control, and the native
        // press response (stretch, lensing) is its affordance.
        let effect = UIGlassEffect(style: .regular)
        effect.isInteractive = true
        sectionBarGlass.effect = effect
    }

    override public func layoutSubviews() {
        // A rotation while the panel is up: the keyboard for the new width.
        if let window, window.screen.bounds.width != matchedScreenWidth, matchedScreenWidth > 0 {
            matchKeyboardHeight(in: window)
        }
        super.layoutSubviews()
        // The last row scrolls clear of the floating bar.
        let bar = embedding.map { $0.barInset.bottom + Self.barHeight } ?? (bounds.maxY - sectionBarGlass.frame.minY)
        let bottom = max(0, bar) + Self.barClearance
        let insets = UIEdgeInsets(top: 4, left: 0, bottom: bottom, right: 0)
        if collectionView.contentInset != insets {
            collectionView.contentInset = insets
            collectionView.verticalScrollIndicatorInsets = insets
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Rebuilds the sections — on first show, and when Recent changed —
    /// after the embedding's own first section, if any.
    public func reload(recents: [Emote]) {
        let next = leadingSections + EmoteComposing.sections(catalog: engine.catalog, recents: recents)
        guard next != sections else { return }
        sections = next
        rebuildSectionBar()
        collectionView.reloadData()
        highlightSection(0)
    }

    private func rebuildSectionBar() {
        sectionBar.arrangedSubviews.forEach { $0.removeFromSuperview() }
        sectionButtons = []
        // No field to type into outside the keyboard: no search, no delete.
        if embedding == nil { sectionBar.addArrangedSubview(searchButton) }
        let symbol = UIImage.SymbolConfiguration(pointSize: 15, weight: .medium)
        for (index, section) in sections.enumerated() {
            let button = UIButton(type: .system)
            button.setImage(UIImage.symbol(named: section.symbol, configuration: symbol), for: .normal)
            button.accessibilityLabel = section.title
            button.addAction(UIAction { [weak self] _ in self?.jump(to: index) }, for: .primaryActionTriggered)
            sectionButtons.append(button)
            if embedding == nil { sectionBar.addArrangedSubview(button) }
        }
        if embedding == nil { sectionBar.addArrangedSubview(deleteButton) } else { sectionStrip.show(sectionButtons) }
    }

    private func jump(to section: Int) {
        guard section < sections.count,
              let header = collectionView.layoutAttributesForSupplementaryElement(
                ofKind: UICollectionView.elementKindSectionHeader, at: IndexPath(item: 0, section: section)
              )
        else { return }
        let insets = collectionView.contentInset
        let end = collectionView.contentSize.height + insets.bottom - collectionView.bounds.height
        let top = min(header.frame.minY - insets.top, max(-insets.top, end))
        collectionView.setContentOffset(CGPoint(x: 0, y: top), animated: false)
        highlightSection(section)
    }

    private func highlightSection(_ section: Int) {
        for (index, button) in sectionButtons.enumerated() {
            button.tintColor = index == section ? .label : .secondaryLabel
        }
        if embedding != nil { sectionStrip.reveal(section, animated: window != nil && showsBar) }
    }

    private func deleteTapped() {
        onBackspace?()
        stopRepeatingDelete()
        // Held down, delete repeats like the keyboard's own key.
        deleteTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.deleteTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
                    MainActor.assumeIsolated { self?.onBackspace?() }
                }
            }
        }
    }

    private func stopRepeatingDelete() {
        deleteTimer?.invalidate()
        deleteTimer = nil
    }

    static func makeLayout() -> UICollectionViewCompositionalLayout {
        UICollectionViewCompositionalLayout { _, environment in
            let width = environment.container.effectiveContentSize.width
            let columns = max(6, Int(width / 46))
            let side = floor((width - 16) / CGFloat(columns))
            let item = NSCollectionLayoutItem(layoutSize: .init(
                widthDimension: .absolute(side), heightDimension: .absolute(side)
            ))
            let group = NSCollectionLayoutGroup.horizontal(
                layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .absolute(side)),
                repeatingSubitem: item, count: columns
            )
            let section = NSCollectionLayoutSection(group: group)
            section.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 8, bottom: 8, trailing: 8)
            let header = NSCollectionLayoutBoundarySupplementaryItem(
                layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .absolute(26)),
                elementKind: UICollectionView.elementKindSectionHeader, alignment: .top
            )
            section.boundarySupplementaryItems = [header]
            return section
        }
    }

    // MARK: - Test seams

    var sectionTitles: [String] { sections.map(\.title) }
    /// The tiles the grid is showing, in reading order.
    var displayedTiles: [EmoteTileView] {
        collectionView.indexPathsForVisibleItems.sorted().compactMap {
            (collectionView.cellForItem(at: $0) as? EmoteTileCell)?.tile
        }
    }
    func select(_ indexPath: IndexPath) {
        collectionView(collectionView, didSelectItemAt: indexPath)
    }
}

extension EmotePickerView: UICollectionViewDataSource, UICollectionViewDelegate {
    public func numberOfSections(in collectionView: UICollectionView) -> Int {
        sections.count
    }

    public func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        sections[section].emotes.count
    }

    public func collectionView(
        _ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath
    ) -> UICollectionViewCell {
        if let cell = leadingCell(at: indexPath) { return cell }
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: EmoteTileCell.reuseID, for: indexPath)
        if dressedPolicy == nil { dressedPolicy = EmoteMotion.keyboardPolicy }
        if let cell = cell as? EmoteTileCell { configure(cell, at: indexPath) }
        return cell
    }

    /// Off-screen holds nothing: the request, the art and the slot go back
    /// at once, not at the cell's next reuse.
    public func collectionView(
        _ collectionView: UICollectionView,
        didEndDisplaying cell: UICollectionViewCell,
        forItemAt indexPath: IndexPath
    ) {
        (cell as? EmoteTileCell)?.tile.clear()
        (cell as? ReactionPanelCell)?.slot.tile.clear()
    }

    public func collectionView(
        _ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String, at indexPath: IndexPath
    ) -> UICollectionReusableView {
        let header = collectionView.dequeueReusableSupplementaryView(
            ofKind: kind, withReuseIdentifier: EmoteSectionHeader.reuseID, for: indexPath
        )
        (header as? EmoteSectionHeader)?.label.text = sections[indexPath.section].title.uppercased()
        // One the library's growth had faded (`setTitleAlpha`).
        header.alpha = 1
        return header
    }

    public func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        guard indexPath.section < sections.count, indexPath.item < sections[indexPath.section].emotes.count else { return }
        // iOS plays it only when keyboard clicks are on; the app's Interface
        // Sounds switch (#471) can silence it too.
        if InterfaceSoundPreference.isOn { UIDevice.current.playInputClick() }
        let emote = sections[indexPath.section].emotes[indexPath.item]
        onSelect?(emote)
        onPick?(emote, indexPath)
    }

    public func scrollViewDidScroll(_ scrollView: UIScrollView) {
        let probe = CGPoint(x: 20, y: scrollView.contentOffset.y + scrollView.contentInset.top + 30)
        if let indexPath = collectionView.indexPathForItem(at: probe) {
            highlightSection(indexPath.section)
        }
    }

    public func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        playback.willBeginDragging()
    }

    public func scrollViewWillEndDragging(
        _ scrollView: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>
    ) {
        if onPullPastEnd != nil { endDragging(velocity: velocity) }
    }

    public func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        playback.didEndDragging(willDecelerate: decelerate)
    }

    public func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        playback.didEndScrolling()
    }

    public func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        playback.didEndScrolling()
    }
}

extension EmotePickerView: UIInputViewAudioFeedback {
    public var enableInputClicksWhenVisible: Bool { true }
}

/// "SMILEYS AND EMOTIONS", small and quiet, like the system emoji keyboard.
final class EmoteSectionHeader: UICollectionReusableView {
    static let reuseID = "EmoteSectionHeader"
    let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.font = .appFont(forTextStyle: .caption2).withSymbolicTraits(.traitBold)
        label.textColor = .secondaryLabel
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            label.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

private extension UIFont {
    func withSymbolicTraits(_ traits: UIFontDescriptor.SymbolicTraits) -> UIFont {
        guard let descriptor = fontDescriptor.withSymbolicTraits(traits) else { return self }
        return UIFont(descriptor: descriptor, size: 0)
    }
}
