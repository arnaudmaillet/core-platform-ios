import DesignSystem
import Testing
import UIKit
@testable import Settings

/// The shape of Settings: eighteen sections in four scopes, in the order of
/// `dev/ACCOUNT_SETTINGS_GAP_REPORT.md`, and the scope wording that tells the
/// viewer which profile a toggle belongs to.
@MainActor
struct SettingsCatalogTests {
    @Test func eighteenSectionsSplitByScope() {
        #expect(SettingsSection.allCases.count == 18)
        #expect(SettingsSection.sections(in: .account) == [.account, .security, .familyAndTeens, .wallet, .adsAndData])
        #expect(SettingsSection.sections(in: .profile) == [.privacy, .safety, .notifications, .whatYouSee, .activity])
        #expect(SettingsSection.sections(in: .device) == [.playback, .display, .emojis, .mediaComments, .language, .storage])
        #expect(SettingsSection.sections(in: .support) == [.help, .legal])
    }

    /// The Wallet row follows the economy's switch (#3096): there with it,
    /// gone — not greyed, and no link opens it — while it is paused.
    @Test func theWalletRowIsThereOnlyWithAWallet() throws {
        #expect(SettingsSection.sections(in: .account, showsWallet: false)
            == [.account, .security, .familyAndTeens, .adsAndData])
        for showsWallet in [true, false] {
            let settings = SettingsViewController(
                switching: nil, switcher: nil, makeDestination: { _ in nil }, onLogout: {}, showsWallet: showsWallet
            )
            settings.view.frame = CGRect(x: 0, y: 0, width: 375, height: 2_000)
            settings.view.layoutIfNeeded()
            let list = try #require(settings.view.subviews.compactMap { $0 as? UICollectionView }.first)
            #expect(list.numberOfItems(inSection: 0) == (showsWallet ? 5 : 4))
            #expect(settings.openSection(named: "wallet") == showsWallet)
        }
    }

    /// App and Device has its own group, out of "App and Legal" (#468), and
    /// says it follows the phone rather than the profile.
    @Test func theDeviceScopeHasItsOwnGroup() {
        #expect(SettingsViewController.headerText(for: .device, activeHandle: "@maya") == "App and Device")
        #expect(SettingsViewController.footerText(for: .device, activeHandle: "@maya")?.contains("this iPhone") == true)
        #expect(SettingsViewController.headerText(for: .support, activeHandle: nil) == "Support and Legal")
    }

    /// A guest (no account, #472) sees this device's settings and Support
    /// and Legal — never the account or profile groups.
    @Test func aGuestSeesDeviceAndSupportOnly() {
        #expect(SettingsViewController.scopes(isGuest: true) == [.device, .support])
        #expect(SettingsViewController.scopes(isGuest: false) == SettingsScope.allCases)
    }

    /// A guest has no profile: the device footer doesn't mention one.
    @Test func theDeviceFooterSpeaksToGuestsWithoutProfiles() {
        #expect(SettingsViewController.footerText(for: .device, activeHandle: nil, isGuest: true) == "Applies to this iPhone.")
        #expect(SettingsViewController.footerText(for: .device, activeHandle: "@maya")?.contains("whichever profile") == true)
    }

    /// Each App and Device page shows its own sections and nothing else.
    @Test func eachDevicePageShowsItsSections() {
        #expect(AppPreferencesViewController.sections(for: .playback) == [.playback, .players, .sounds])
        #expect(AppPreferencesViewController.sections(for: .display) == [.appearance, .care, .motion])
        #expect(AppPreferencesViewController.sections(for: .emojis) == [.emojis])
        #expect(AppPreferencesViewController.sections(for: .mediaComments) == [.band, .subtitles, .muted])
        #expect(AppPreferencesViewController.sections(for: .language) == [.language])
        #expect(AppPreferencesViewController.sections(for: .storage).isEmpty, "Storage has its own screen (#899)")
        for section in SettingsSection.sections(in: .device) where section != .storage {
            let page = AppPreferencesViewController(page: section)
            page.loadViewIfNeeded()
            #expect(page.title == section.title)
        }
    }

    /// Neither the reaction band (#2339) nor the subtitles (#3151) have a
    /// Background row: the grounds they tinted are gone, the letters wear
    /// their own outline.
    @Test func commentsOnMediaHaveNoBackgroundRow() {
        #expect(AppPreferencesViewController.items(in: .band) == [.bandSwitch, .opacity, .speed, .dontCoverPeople])
        #expect(!AppPreferencesViewController.footer(.band).contains("Background"))
        #expect(AppPreferencesViewController.items(in: .subtitles) == [.subtitlesSwitch])
        #expect(!AppPreferencesViewController.footer(.subtitles).contains("Background"))
    }

    /// Save Battery in Low Power Mode sits on its own under App and Device and says
    /// what Low Power Mode changes, and that the viewer's own settings come
    /// back (#1808).
    @Test func saveBatterySaysWhatItChanges() {
        #expect(SettingsViewController.saveBatteryTitle == "Save Battery in Low Power Mode")
        let footer = SettingsViewController.saveBatteryFooter
        #expect(footer.contains("Low Power Mode"))
        #expect(footer.contains("emojis stay still"))
        #expect(footer.contains("Reduce Motion"))
        #expect(footer.contains("play on their own"))
        #expect(footer.contains("song is off"))
        #expect(footer.contains("full screen still plays"))
        #expect(footer.contains("come back"))
    }

    @Test func theLanguageRowNamesTheAppLanguage() {
        #expect(!AppPreferencesViewController.currentLanguageName().isEmpty)
        #expect(AppPreferencesViewController.footer(.language).contains("English"))
    }

    /// Every section can stand in for itself before it is built: a title, an
    /// icon of its own and something to say on its coming-soon page.
    @Test func everySectionHasATitleAnIconAndPlannedItems() {
        for section in SettingsSection.allCases {
            #expect(!section.title.isEmpty)
            #expect(!section.plannedItems.isEmpty, "\(section) has nothing to announce")
        }
        let symbols = SettingsSection.allCases.map(\.symbolName)
        #expect(Set(symbols).count == symbols.count)
    }

    /// Every root row draws one of the owner's glyphs, in OUTLINE (#2894, the
    /// owner's choice: the mockup's left column), the Emojis row included,
    /// and each resolves.
    @Test func everyRootRowDrawsTheOwnersOutline() {
        for section in SettingsSection.allCases {
            let symbol = AppSymbol(rawValue: section.symbolName)
            #expect(symbol != nil, "\(section) draws \(section.symbolName), not one of the owner's glyphs")
            #expect(symbol?.isFill == false && symbol == symbol?.outline, "\(section) is not an outline")
            #expect(UIImage.symbol(named: section.symbolName) != nil, "\(section)'s glyph does not resolve")
        }
        #expect(SettingsSection.emojis.symbol == .emote, "the page's outline, as the emote buttons' (#3034)")
        #expect(SettingsSection.notifications.symbol == .bell, "no badge in a settings row")
    }

    /// The raw values are the `-open-settings <section>` QA vocabulary.
    @Test func rawValuesRoundTrip() {
        for section in SettingsSection.allCases {
            #expect(SettingsSection(rawValue: section.rawValue) == section)
        }
    }

    @Test func theProfileScopeNamesTheActiveProfile() {
        #expect(SettingsViewController.headerText(for: .profile, activeHandle: "@maya") == "Profile · @maya")
        #expect(SettingsViewController.footerText(for: .profile, activeHandle: "@maya")?.contains("@maya only") == true)
    }

    /// Before the active profile is known the header says "Profile", never a
    /// guessed name.
    @Test func theProfileScopeDoesNotGuessBeforeItKnows() {
        #expect(SettingsViewController.headerText(for: .profile, activeHandle: nil) == "Profile")
        #expect(SettingsViewController.footerText(for: .profile, activeHandle: nil) == "Applies to the active profile only.")
    }

    @Test func theAccountScopeSaysItFollowsEveryProfile() {
        #expect(SettingsViewController.headerText(for: .account, activeHandle: "@maya") == "Account-Wide")
        #expect(SettingsViewController.footerText(for: .account, activeHandle: "@maya") == "Applies to every profile on this account.")
        #expect(SettingsViewController.footerText(for: .support, activeHandle: nil) == nil)
    }
}
