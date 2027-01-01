/// A count as every badge writes it: "99+" past 99, one rule for the inbox's
/// rows and segments, the profile switcher and the tab bar.
public enum BadgeCount {
    /// The most a badge writes in full.
    public static let most = 99
    /// The widest text a badge can hold.
    public static let widest = text(for: most + 1)

    public static func text(for count: Int) -> String {
        count > most ? "\(most)+" : String(count)
    }
}
