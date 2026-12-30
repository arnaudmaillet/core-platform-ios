import UIKit

public extension AppIconButton {
    /// The button's symbol plays `symbol`'s animation when it is tapped
    /// (#3179), nil for none.
    ///
    /// ⚠️ ONLY WHERE THE ICON STAYS ON SCREEN after the tap: one whose action
    /// opens another screen stays still (the owner, 2026-12-25).
    /// ⚠️ A BUTTON COSTS NOTHING UNTIL ITS TAP, which makes the icon: a list
    /// scrolled past makes none.
    func animate(_ symbol: AnimatedIcon.Symbol?, role: SymbolRole = .control) {
        guard symbol != tapMotion?.symbol || role != tapMotion?.role else { return }
        stopIcon()
        animatedIcon = nil
        tapMotion = symbol.map { ($0, role) }
    }

    /// Today's symbol, now: a recycled row's next post never sees it move.
    func stopIcon() { animatedIcon?.stop() }

    /// Whether the animation is this tap's motion: a site's own pop gives way.
    var iconAnswersTap: Bool { animatedIcon?.answersTap == true }

    #if DEBUG
    /// For tests: whether the icon is moving.
    var debugIconMoves: Bool { animatedIcon?.isMoving == true }
    /// For tests: whether a tap has made it.
    var debugHasIcon: Bool { animatedIcon != nil }
    #endif
}

extension AppIconButton {
    /// The viewer's tap. Nothing while another view stands for the symbol.
    func playIcon() {
        guard glyphStandIn == nil else { return }
        if animatedIcon == nil, let tapMotion {
            animatedIcon = AnimatedButtonIcon(
                tapMotion.symbol, role: tapMotion.role, on: self, configuration: drawnConfiguration, restInk: .label
            )
            // What it shows now, still: the tap starts from there.
            animatedIcon?.show(isOn: isSelected, of: iconSubject)
        }
        refreshAnimatedIcon()
        animatedIcon?.tapped()
    }

    /// Its symbol moves by its own animation or not at all.
    var hasOwnMotion: Bool { tapMotion != nil }

    /// ⚠️ UIKit fades a button's tint when its state changes: a quick second
    /// tap uncovered a grey star turning gold, and the bar's star faded the
    /// card's (filmed 2026-12-27).
    func showStill(_ change: () -> Void) {
        UIView.performWithoutAnimation {
            change()
            updateConfiguration()
            layoutIfNeeded()
        }
    }

    var drawnConfiguration: UIImage.SymbolConfiguration {
        configuration?.preferredSymbolConfigurationForImage ?? AppSymbol.fixed(15)
    }

    /// The size and the inks the button draws its own symbol in.
    func refreshAnimatedIcon() {
        guard let animatedIcon else { return }
        animatedIcon.configuration = drawnConfiguration
        animatedIcon.restInk = configuration?.baseForegroundColor ?? .label
        animatedIcon.onInk = selectedTint
    }
}
