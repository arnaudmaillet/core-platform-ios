import Foundation

/// The economy's ONE switch (#3094; the owner, 2026-12-22: « Pour l'instant on
/// met les mises de côté et on fonctionne avec des likes classiques »): the
/// stakes, the balance, the claim, the wallet, the Shop, the crowns and the
/// countries they open are PAUSED, not deleted.
///
/// - **Off by default**, in Debug and Release: a like is a like (free, one
///   per person, taken back by a second tap), nothing shows a balance, every
///   country is open.
/// - **`-economy`** (or, in DEBUG, the dashboard's switch) brings the whole
///   economy back, as it was.
///
/// ⚠️ THE ONE READ. The composition root asks here and hands each screen what
/// follows from it — the likes it spends through (`WalletStaking`), a balance
/// or none, the countries — so a screen seldom asks, and none reads the
/// launch argument.
public enum Economy {
    /// Read once: the stores are built on the answer, so a change in the
    /// dashboard takes effect on the next launch.
    public static let isOn = DebugFlags.isOn("-economy")
}
