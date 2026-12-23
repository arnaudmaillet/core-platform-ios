import Foundation
import Testing
@testable import LaunchArguments

/// The economy's one switch (#3094, #3095): paused unless `-economy` is
/// passed, or the DEBUG dashboard's switch is on.
struct EconomyTests {
    private func isOn(_ arguments: [String], _ defaults: UserDefaults) -> Bool {
        DebugFlags.isOn("-economy", arguments: arguments, defaults: defaults)
    }

    @Test func theEconomyIsPausedByDefaultAndTheArgumentBringsItBack() throws {
        let store = try #require(UserDefaults(suiteName: "economy-\(UUID().uuidString)"))
        #expect(!isOn(["app"], store))
        #expect(isOn(["app", "-economy"], store))
        DebugFlags.set("-economy", on: true, defaults: store)
        #expect(isOn(["app"], store))
    }

    /// The dashboard lists it, and says it waits for the next launch: the
    /// stores are built on the answer.
    @Test func theDashboardListsTheSwitch() throws {
        let flag = try #require(DebugFlags.all.first { $0.argument == "-economy" })
        #expect(flag.appliesAtLaunch)
    }

    /// ⚠️ ONE READ. Every other place asks `Economy.isOn`: a screen reading
    /// the launch argument itself would be a second switch.
    @Test func onlyTheSwitchReadsTheArgument() {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        var readers: [String] = []
        for folder in ["App", "Packages"] {
            let files = FileManager.default.enumerator(
                at: root.appendingPathComponent(folder), includingPropertiesForKeys: nil
            )
            while let url = files?.nextObject() as? URL {
                let path = url.path
                guard url.pathExtension == "swift", !path.contains("/Tests/"), !path.contains("/.build/"),
                      let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
                if text.contains("(\"-economy\")") { readers.append(url.lastPathComponent) }
            }
        }
        #expect(readers == ["Economy.swift"])
    }
}
