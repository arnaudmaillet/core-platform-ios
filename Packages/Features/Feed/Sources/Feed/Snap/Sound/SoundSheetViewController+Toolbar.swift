import CoreNavigation
import DesignSystem
import UIKit

/// The sheet's toolbar, one of two (#3164):
///
/// ```
///  (   Use this sound   ) (☆) (➤)     the sound can be reused
///  (   ☆ Save   ) (   ➤ Share   )     it can't, whatever the reason
/// ```
///
/// The first one's place left empty beside two icons read as a bug (the owner,
/// 2026-12-24): save and share take it, half each, on the bar's ordinary glass.
/// The pink stays "Use this sound"'s, and the sheet gives no reason.
extension SoundSheetViewController {
    enum ToolbarID {
        static let use = "soundSheet.use"
        static let save = "soundSheet.save"
        static let share = "soundSheet.share"
    }

    /// The largest text size the two wide words follow: past it "Saved" would
    /// be cut in half a 320 pt bar.
    static let wideWordsMaximumTextSize: UIContentSizeCategory = .extraExtraLarge

    /// The toolbar here and on a pushed section, for the sound's state: each
    /// screen keeps its own items, and only what changed is handed over.
    func refreshToolbar() {
        let run = toolbarRun(in: sheetBarStore, over: toolbarItems)
        useItem = run.first { $0.identifier == ToolbarID.use }
        useControl = useItem?.customView as? StretchedBarLabel
        bookmarkItem = run.first { $0.identifier == ToolbarID.save }
        sheetBarStore.apply(toolbar: run, to: self, animated: viewIfLoaded?.window != nil)
        guard let section = pushedGallery else { return }
        sectionBarStore.apply(
            toolbar: toolbarRun(in: sectionBarStore, over: section.toolbarItems), to: section,
            animated: section.viewIfLoaded?.window != nil
        )
    }

    /// ⚠️ BESIDE ITS WORD, SAVED OR NOT IS A NEW ITEM, UNDER THE SAME IDENTIFIER
    /// (the owner, 2026-12-25: "il faut passer par le morphing natif iOS"). Changed in
    /// place, the star and the word swap in one frame. A new instance makes the
    /// bar blur the old content into the new one, both ways, and take a tap in
    /// the middle of it; its bubble does not move. Filmed on iOS 27, and
    /// refused:
    /// - another identifier, or none: the bubble swells into its neighbours;
    /// - `setSymbolImage(_:contentTransition: .replace)`: the star is filled in
    ///   the bar's ink and turns gold on its last frame, and a word has no such
    ///   transition.
    ///
    /// Tapped, that new item's star plays its own passage (#3179) from the state
    /// it leaves. The star alone keeps its item: it fills or empties in place,
    /// and a tap in the middle of it turns it round.
    private func toolbarRun(in store: BarItemStore, over shown: [UIBarButtonItem]?) -> [UIBarButtonItem] {
        let saved = savedSounds.isSaved(sound.id)
        let wide = onUseSound == nil
        let share = store.item(ToolbarID.share, variant: wide) { wide ? makeWideShare() : makeShareIcon() }
        let save = store.item(ToolbarID.save, variant: wide ? [wide, saved] : [wide]) {
            let before = shown?.first { $0.identifier == ToolbarID.save }?.customView as? StretchedBarLabel
            return wide ? makeWideSave(saved: saved, after: before, beside: share) : makeSaveIcon(saved: saved)
        } update: { item in
            guard let star = item.animatedIcon, !star.show(isOn: saved) else { return }
            item.image = BarItems.glyph(SaveStar.image(saved: saved))
        }
        // The label follows the state, like the feed's: "Save" and "Saved"
        // are different offers to a reader who cannot see the fill.
        let spoken: NSObject = save.customView ?? save
        spoken.accessibilityLabel = saved ? "Sound saved" : "Save sound"
        // Each in its own bubble: a separator before every item but the first.
        let end = [save, store.separator(before: ToolbarID.share), share]
        guard !wide else { return end }
        return [store.item(ToolbarID.use, make: makeUse), store.separator(before: ToolbarID.save)] + end
    }

    /// **"USE THIS SOUND" FILLS THE BAR BY AUTO LAYOUT, NOT BY ARITHMETIC.**
    /// There is no flexible-width bar item, and a `.prominent` title item's
    /// `width` is IGNORED on iOS 27 (set to 266, drawn at its title's ~144).
    /// A custom view that hugs nothing and asks, at the lowest priority, for
    /// more room than any bar has is stretched by the bar to exactly what the
    /// other items leave — measured on iOS 27 — whatever the width, the text
    /// size or the OS's bar margins (`BarItems.stretched`). Its bubble is the
    /// BAR's, prominent in the theme's pink: the item draws no glass of its
    /// own (the bar contract, `dev/BAR_CONTRACT.md`).
    private func makeUse() -> UIBarButtonItem {
        let use = BarItems.stretched(id: ToolbarID.use, title: "Use this sound", prominent: true) { [weak self] in
            self?.useSound()
        }
        use.label.accessibilityIdentifier = "sound.use"
        return use.item
    }

    /// The family's share glyph (#2416), not `.action`.
    private func makeShareIcon() -> UIBarButtonItem {
        let share = UIBarButtonItem()
        share.primaryAction = UIAction { [weak self, weak share] _ in self?.share(from: share) }
        share.image = BarItems.glyph(AppSymbol.send.image(role: .control))
        share.accessibilityLabel = "Share sound"
        return share
    }

    private func makeSaveIcon(saved: Bool) -> UIBarButtonItem {
        // ⚠️ AN ACTION WITHOUT AN IMAGE, the glyph on the ITEM: an action's
        // image is re-applied to its item when it fires (R7).
        let save = UIBarButtonItem()
        save.primaryAction = UIAction { [weak self, weak save] _ in
            save?.animatedIcon?.tapped()
            self?.toggleSaved()
        }
        save.image = BarItems.glyph(SaveStar.image(saved: saved))
        save.animatedIcon = AnimatedBarIcon(
            .star, on: save, onInk: SaveStar.tint, traits: barTraits,
            rest: { [weak self, weak save] in
                guard let self else { return }
                save?.image = BarItems.glyph(SaveStar.image(saved: savedSounds.isSaved(sound.id)))
            }
        )
        return save
    }

    /// Where the bar's appearance is read.
    private var barTraits: () -> UITraitCollection {
        { [weak self] in self?.navigationController?.toolbar.traitCollection ?? .current }
    }

    private func makeWideShare() -> UIBarButtonItem {
        weak var item: UIBarButtonItem?
        let share = BarItems.stretched(
            id: ToolbarID.share, title: "Share", image: AppSymbol.send.image(role: .control),
            maximumTextSize: Self.wideWordsMaximumTextSize
        ) { [weak self] in self?.share(from: item) }
        item = share.item
        share.label.accessibilityLabel = "Share sound"
        return share.item
    }

    /// Half the bar, `share` the other half (#3164).
    private func makeWideSave(saved: Bool, after before: StretchedBarLabel?, beside share: UIBarButtonItem) -> UIBarButtonItem {
        let save = BarItems.stretched(
            id: ToolbarID.save, title: saved ? "Saved" : "Save", image: SaveStar.image(saved: saved),
            maximumTextSize: Self.wideWordsMaximumTextSize
        ) { [weak self] in self?.toggleSaved() }
        save.label.animate(.star, isOn: saved, onInk: SaveStar.tint, inPlaceOf: before)
        if let share = share.customView as? StretchedBarLabel { save.label.sharesWidth(with: share) }
        return save.item
    }

    // MARK: - Saved

    /// Saves the sound, or unsaves it; the toolbar follows.
    private func toggleSaved() {
        MemberGates.toggle(.saveSound, from: self, isOn: { [savedSounds, sound] in savedSounds.isSaved(sound.id) }, flip: { [weak self] in
            guard let self else { return }
            let saved = savedSounds.toggle(sound.id)
            // The fill says it; the hand feels it, saving only (#803, #1881).
            Feedback.toggled(on: saved)
            trace("saved \(sound.id): \(saved)")
        }, then: { [weak self] in self?.refreshToolbar() })
    }

    /// The bookmark's glyph for the sound's state — what a test reads.
    var bookmarkSymbol: String { SaveStar.symbol(saved: savedSounds.isSaved(sound.id)) }

    #if DEBUG
    /// Presses the save item, as a tap would.
    func debugToggleSaved() { toggleSaved() }
    #endif
}
