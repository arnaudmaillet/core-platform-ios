import DesignSystem
import Foundation

/// Who a settings section applies to. One account owns several profiles, so
/// the root list says it on screen: a viewer who switches profile must know
/// which toggles follow them and which stay behind.
package enum SettingsScope: Int, CaseIterable, Sendable {
    /// Follows the login: every profile on the account shares it.
    case account
    /// Belongs to the active profile only; switching profile switches it.
    case profile
    /// This install: playback, display, language, storage (#468). Follows
    /// the iPhone, neither the account nor the profile.
    case device
    /// Help and the legal pages.
    case support
}

/// The sections of Settings, in on-screen order, grouped by scope.
///
/// The tree is the one in `dev/ACCOUNT_SETTINGS_GAP_REPORT.md` (*Target
/// structure*). A section with no live row yet still appears: its child is an
/// honest "coming soon" page naming what will live there, so the shape of the
/// finished screen is visible and every later slice has a home (#381, epic
/// #420).
package enum SettingsSection: String, CaseIterable, Sendable {
    // Account-wide
    case account
    case security
    case familyAndTeens
    case wallet
    case adsAndData
    // Per profile
    case privacy
    case safety
    case notifications
    case whatYouSee
    case activity
    // App and device (#468)
    case playback
    case display
    case emojis
    case mediaComments
    case language
    case storage
    // Support and legal
    case help
    case legal

    package var scope: SettingsScope {
        switch self {
        case .account, .security, .familyAndTeens, .wallet, .adsAndData: .account
        case .privacy, .safety, .notifications, .whatYouSee, .activity: .profile
        case .playback, .display, .emojis, .mediaComments, .language, .storage: .device
        case .help, .legal: .support
        }
    }

    package var title: String {
        switch self {
        case .account: "Account"
        case .security: "Security and Login"
        case .familyAndTeens: "Family and Teens"
        case .wallet: "Wallet and Purchases"
        case .adsAndData: "Ads and Data"
        case .privacy: "Privacy"
        case .safety: "Safety and Interactions"
        case .notifications: "Notifications"
        case .whatYouSee: "What You See"
        case .activity: "Your Activity"
        case .playback: "Playback and Sound"
        case .display: "Display"
        case .emojis: "Emojis"
        case .mediaComments: "Comments on Media"
        case .language: "Language"
        case .storage: "Storage"
        case .help: "Help and Support"
        case .legal: "Legal and About"
        }
    }

    /// The root row's glyph: the owner's, one per row, every one an OUTLINE
    /// (#2894: the owner chose the outline set on 2026-12-13, the mockup's
    /// left column), the Emojis row included. Named by `rawValue`, not by
    /// role: the emote's role fills it everywhere else.
    package var symbol: AppSymbol {
        switch self {
        case .account: .account
        case .security: .key
        case .familyAndTeens: .family
        case .wallet: .wallet
        case .adsAndData: .target
        case .privacy: .lock
        case .safety: .shieldCheck
        // The bell with no badge: a settings row is no unread mark (#2894).
        case .notifications: .bell
        case .whatYouSee: .eye
        case .activity: .activity
        case .playback: .playback
        case .display: .display
        case .emojis: .emote
        case .mediaComments: .photoComment
        case .language: .globe
        case .storage: .storage
        case .help: .help
        case .legal: .legal
        }
    }

    /// The root row's glyph by name, drawn by `UIImage.symbol(named:)`.
    package var symbolName: String { symbol.rawValue }

    /// What the section will hold, shown on its "coming soon" page until the
    /// rows exist. Plain words, no promises of dates.
    package var plannedItems: [String] {
        switch self {
        case .account: ["Email and phone", "Date of birth and profiles", "Deactivate, delete or download your data"]
        case .security: ["Two-factor authentication and backup codes", "Where you're logged in"]
        case .familyAndTeens: ["Teen protections", "Quiet hours", "Parental supervision"]
        case .wallet: ["Balance and transaction history", "Restore purchases", "Spending limits"]
        case .adsAndData: ["Personalised ads", "Consents", "Why you see an ad"]
        case .privacy: ["Private account and follow requests", "Who can comment and message you", "Location sharing"]
        case .safety: ["Blocked and muted accounts", "Hidden words", "Your reports and account status"]
        case .notifications: ["Push notifications by category", "Email notifications", "Pause and quiet hours"]
        case .whatYouSee: ["Sensitive content", "Personalised recommendations", "Your interests"]
        case .activity: ["Recently deleted", "Likes and history", "Time limits and breaks"]
        case .playback: ["Autoplay", "Background play"]
        case .display: ["Light, dark or system appearance", "Reduce motion"]
        case .emojis: ["Animated emojis"]
        case .mediaComments: ["Reaction band", "Muted words and accounts", "Subtitles"]
        case .language: ["App language"]
        case .storage: ["Usage by category", "Storage limit", "Use less cellular data"]
        case .help: ["Help Center", "Contact support", "Report a problem"]
        case .legal: ["Terms of Service and Privacy Policy", "Community Guidelines", "Legal notice and licences"]
        }
    }

    /// The sections of one scope, in on-screen order. `showsWallet` false
    /// (#3096, the economy paused): the Wallet row is gone, not greyed.
    package static func sections(in scope: SettingsScope, showsWallet: Bool = true) -> [SettingsSection] {
        allCases.filter { $0.scope == scope && (showsWallet || $0 != .wallet) }
    }
}
