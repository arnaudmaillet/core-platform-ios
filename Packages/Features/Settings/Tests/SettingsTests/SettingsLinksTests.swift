import Foundation
import SettingsInterface
import Testing
import UIKit
@testable import Settings

/// Help and Support / Legal and About (#391): every page App Review and the
/// DSA ask about has a row, and a page that isn't published says so.
@MainActor
struct SettingsLinksTests {
    @Test func noPageIsLiveYet() {
        // #424 tracks the real URLs; until then nothing may point at a page
        // that does not exist.
        #expect(SettingsLinks.current == SettingsLinks())
    }

    @Test func legalListsEveryRequiredPageAndTheVersion() throws {
        let screen = SettingsLinksViewController.legal(links: .current, version: "1.0 (42)")
        screen.loadViewIfNeeded()
        let titles = try rows(of: screen).map(\.title)
        #expect(titles.contains("Terms of Service"))
        #expect(titles.contains("Privacy Policy"))
        #expect(titles.contains("Community Guidelines"))
        #expect(titles.contains("Legal Notice"))
        #expect(titles.contains("Transparency Reports"))
        #expect(titles.last == "Version")
        // The third-party licences (#1128), an app page, never "Coming Soon".
        let acknowledgements = try #require(try rows(of: screen).first { $0.title == "Acknowledgements" })
        #expect(acknowledgements.opensAcknowledgements && !acknowledgements.isComingSoon)
    }

    /// Every package the app ships carries its licence, an MIT one in full,
    /// and an Apache package shows its NOTICE before the licence. Phosphor
    /// Icons is gone with its last drawing, the heart (#2894).
    @Test func theAcknowledgementsCarryEveryLicence() throws {
        let acknowledgements = try #require(Acknowledgements.bundled)
        let names = acknowledgements.packages.map(\.name)
        for name in ["GRDB.swift", "Connect-Swift", "Lottie", "SwiftProtobuf", "SwiftNIO"] {
            #expect(names.contains(name), "\(name) is missing")
        }
        #expect(!names.contains("Phosphor Icons"), "no Phosphor drawing ships any more")
        let grdb = try #require(acknowledgements.packages.first { $0.name == "GRDB.swift" })
        #expect(grdb.license == "MIT")
        #expect(acknowledgements.licenseText(for: grdb).contains("Gwendal Rou"))
        #expect(acknowledgements.apache2.contains("Apache License"))
        let nio = try #require(acknowledgements.packages.first { $0.name == "SwiftNIO" })
        let text = acknowledgements.licenseText(for: nio)
        #expect(text.contains("Apache License"))
        #expect(try #require(nio.notice).isEmpty == false)
        let notice = Acknowledgements.reflowed(try #require(nio.notice))
        #expect(text.range(of: notice)!.lowerBound < text.range(of: "Apache License")!.lowerBound)
        // Reflowed: a paragraph is one line, not the file's 80 columns.
        #expect(Acknowledgements.reflowed("a\nb\n\nc") == "a b\n\nc")
    }

    /// The art the app draws that is not ours is credited, as its licence
    /// asks (#2959): the round flags' MIT notice in full, the animated
    /// emoji's CC BY 4.0 attribution with the licence's link and the changes
    /// made. The texts are those of the files beside the art, which stay
    /// where they are.
    @Test func theAcknowledgementsCreditTheFlagsAndTheAnimatedEmoji() throws {
        let acknowledgements = try #require(Acknowledgements.bundled)
        #expect(acknowledgements.artwork.map(\.name) == ["Round country flags", "Animated emoji"])

        let flags = try #require(acknowledgements.artwork.first { $0.name == "Round country flags" })
        #expect(flags.license == "MIT")
        #expect(flags.use == "circle-flags by HatScripts")
        let flagsLicense = try String(contentsOf: Self.packages.appendingPathComponent(
            "Features/Maps/Sources/Maps/Resources/Flags/LICENSE"
        ), encoding: .utf8)
        let mitNotice = try #require(flagsLicense.range(of: "Copyright (c) 2024 HatScripts")).lowerBound
        let mitText = Acknowledgements.reflowed(String(flagsLicense[mitNotice...]))
        #expect(acknowledgements.licenseText(for: flags).contains(mitText))

        let emoji = try #require(acknowledgements.artwork.first { $0.name == "Animated emoji" })
        #expect(emoji.license == "CC BY 4.0")
        #expect(emoji.use == "Noto Emoji Animation by Google")
        let emojiText = acknowledgements.licenseText(for: emoji)
        #expect(emojiText.contains("https://creativecommons.org/licenses/by/4.0/legalcode"))
        let emoteCredits = try String(contentsOf: Self.packages.appendingPathComponent(
            "Core/EmoteKit/Sources/EmoteKit/Resources/ACKNOWLEDGEMENTS.md"
        ), encoding: .utf8)
        let changes = try #require(emoteCredits.components(separatedBy: "\n\n").first { $0.hasPrefix("Changes made:") })
        #expect(emojiText.contains(Acknowledgements.reflowed(changes)))
    }

    /// Both artwork entries show on the page, in their own section after the
    /// software, and a row opens its licence.
    @Test func theAcknowledgementsPageShowsTheArtworkAndOpensItsLicence() throws {
        let acknowledgements = try #require(Acknowledgements.bundled)
        let screen = AcknowledgementsViewController(acknowledgements: acknowledgements)
        let navigation = UINavigationController(rootViewController: screen)
        screen.loadViewIfNeeded()
        let list = try #require(screen.view.subviews.compactMap { $0 as? UICollectionView }.first)
        typealias Section = AcknowledgementsViewController.Section
        typealias Source = UICollectionViewDiffableDataSource<Section, Acknowledgements.Entry>
        let source = try #require(list.dataSource as? Source)
        let snapshot = source.snapshot()
        #expect(snapshot.sectionIdentifiers == [.software, .artwork])
        #expect(snapshot.itemIdentifiers(inSection: .artwork).map(\.name) == ["Round country flags", "Animated emoji"])
        #expect(snapshot.itemIdentifiers(inSection: .software).map(\.name).contains("GRDB.swift"))

        let flags = try #require(acknowledgements.artwork.first)
        let flagsRow = try #require(source.indexPath(for: flags))
        screen.collectionView(list, didSelectItemAt: flagsRow)
        let page = try #require(navigation.topViewController as? LicenseTextViewController)
        #expect(page.title == "Round country flags")
    }

    @Test func aRowWithoutAPageIsComingSoonAndOneWithAPageIsNot() {
        let missing = SettingsLinksViewController.Row.link("Terms", symbol: "doc", url: nil)
        #expect(missing.isComingSoon)
        let live = SettingsLinksViewController.Row.link("Terms", symbol: "doc", url: URL(string: "https://example.org/terms"))
        #expect(!live.isComingSoon)
        #expect(!SettingsLinksViewController.Row.info("Version", symbol: "info.circle", value: "1.0").isComingSoon)
    }

    @Test func helpOffersTheContactPoint() throws {
        let screen = SettingsLinksViewController.help(links: SettingsLinks(contactSupport: URL(string: "mailto:support@example.org")))
        screen.loadViewIfNeeded()
        let contact = try #require(try rows(of: screen).first { $0.title == "Contact Support" })
        #expect(!contact.isComingSoon)
    }

    @Test func theVersionReadsShortVersionAndBuild() {
        #expect(!SettingsLinksViewController.appVersion().isEmpty)
    }

    /// `Packages/`, where the art's own licence files are.
    private static var packages: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // SettingsTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // Settings
            .deletingLastPathComponent() // Features
            .deletingLastPathComponent() // Packages
    }

    private func rows(of screen: SettingsLinksViewController) throws -> [SettingsLinksViewController.Row] {
        let list = try #require(screen.view.subviews.compactMap { $0 as? UICollectionView }.first)
        let source = try #require(list.dataSource as? UICollectionViewDiffableDataSource<Int, SettingsLinksViewController.Row>)
        return source.snapshot().itemIdentifiers
    }
}
