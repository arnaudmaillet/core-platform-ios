import CoreStorage
import Foundation
import Testing
@testable import Wallet

/// The wallet's ages are the `age` role (#3028), and VoiceOver hears them
/// whole: "5 minutes ago", never "5m".
@MainActor
struct WalletAgeTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func transaction(secondsAgo: TimeInterval) -> WalletTransaction {
        WalletTransaction(
            id: "tx", currency: .likes, delta: 10, balanceAfter: 120, kind: .claim,
            createdAt: Self.now.addingTimeInterval(-secondsAgo), reference: nil
        )
    }

    @Test func aRowShowsTheShortAgeAndSpeaksItWhole() {
        let row = transaction(secondsAgo: 300)
        #expect(WalletHistoryViewController.subtitle(for: row, now: Self.now).hasPrefix("5m · Balance "))
        #expect(WalletHistoryViewController.spokenSubtitle(for: row, now: Self.now).hasPrefix("5 minutes ago, Balance "))
    }

    @Test func pastAWeekARowShowsADateNeverWeeks() {
        let row = transaction(secondsAgo: 30 * 86_400)
        let line = WalletHistoryViewController.subtitle(for: row, now: Self.now)
        #expect(!line.contains("w ·") && !line.contains("d ·"), "\(line)")
        #expect(WalletHistoryViewController.spokenSubtitle(for: row, now: Self.now).hasPrefix("on "))
    }
}
