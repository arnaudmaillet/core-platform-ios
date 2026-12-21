import Foundation
import Testing
import UIKit
@testable import DesignSystem

/// The owner's lots 1–12 (#2954): every glyph the app still drew from SF
/// Symbols, redrawn in their family and imported as `core.*` symbolsets,
/// outline and `.fill`, before any site draws them (#2953, #2955–#2958).
///
/// - **The list** below is every new name, lot by lot, as the name table in
///   `dev/symbols/family/README.md` gives it: the manifest's lot glyphs
///   (`dev/symbols/family/manifest.json`), no more, no less.
/// - **Both faces load** through the app's one way in,
///   `UIImage.symbol(named:)`, as symbol images that paint, pair with each
///   other (`outline` / `filled`) and carry a VoiceOver label of their own.
///
/// The set's other checks (whole in the image, faithful to the preview,
/// within the family's band) already run on every `AppSymbol` case.
@MainActor
struct IconFamilyLotsTests {
    nonisolated static let names: [String] = [
        // Lot 1.
        "core.alert", "core.warning", "core.sync.error", "core.check", "core.check.circle", "core.verified",
        "core.info", "core.question", "core.close", "core.close.circle", "core.plus.circle", "core.minus.circle",
        "core.circle", "core.circle.dashed", "core.prohibited", "core.clock", "core.hourglass", "core.wifi",
        "core.wifi.slash", "core.wifi.alert", "core.more", "core.eye.slash",
        // Lot 2.
        "core.profile", "core.profile.check", "core.profile.question", "core.profile.remove", "core.profile.clock",
        "core.profile.shield", "core.people", "core.hand.raised", "core.hand.raised.slash", "core.thumbs.down",
        "core.mention", "core.envelope", "core.phone", "core.captions", "core.message.check", "core.reply",
        "core.inbox", "core.report",
        // Lot 3.
        "core.music.note", "core.music.note.slash", "core.speaker", "core.speaker.low", "core.speaker.slash",
        "core.waveform", "core.video.play", "core.video", "core.video.slash", "core.film", "core.pip", "core.posts",
        "core.carousel", "core.expand", "core.collapse", "core.book", "core.folder", "core.keyboard",
        // Lot 4.
        "core.filters", "core.bolt", "core.bolt.slash", "core.bolt.auto", "core.camera.flip", "core.aspect.ratio",
        "core.grid", "core.grid.off", "core.grain", "core.countdown.three", "core.countdown.ten", "core.backspace",
        // Lot 5.
        "core.align.left", "core.align.center", "core.align.right", "core.text.format", "core.text.abc",
        "core.letter", "core.letter.box", "core.text.size", "core.quote", "core.text.slash", "core.list.bullet",
        "core.hashtag", "core.return", "core.filter", "core.sliders", "core.arrow.up.left",
        // Lot 6.
        "core.scissors", "core.crop", "core.rotate", "core.undo", "core.refresh", "core.wand", "core.sparkles",
        "core.mirror", "core.layers", "core.split", "core.compress", "core.speed", "core.continue",
        "core.draft.scheduled", "core.square", "core.chevron.up.down",
        // Lot 7.
        "core.moon", "core.contrast", "core.saturation", "core.temperature", "core.swirl", "core.waves",
        // Lot 8.
        "core.location", "core.location.slash", "core.mappin", "core.mappin.slash", "core.mappin.circle",
        "core.mappin.circle.slash", "core.mappin.ground", "core.move", "core.trophy", "core.shop", "core.airplane",
        "core.calendar", "core.briefcase",
        // Lot 9.
        "core.heart.circle", "core.flame", "core.gift", "core.palette", "core.app.badge", "core.link.external",
        "core.food", "core.leaf", "core.lightbulb", "core.party", "core.cup", "core.infinity", "core.hand.wave",
        "core.cart.minus", "core.copyright",
        // Lot 10.
        "core.smartphone", "core.tablet", "core.laptop", "core.devices", "core.smartphone.waves", "core.antenna",
        "core.smartphone.lock", "core.key.scan", "core.server", "core.shield", "core.apps.linked",
        // Lot 11.
        "core.document", "core.document.search", "core.archive", "core.document.download", "core.download",
        "core.export", "core.chart", "core.health", "core.transparency", "core.motion", "core.bug",
        // Lot 12: the tag, the two open-comments glyphs (#3008), and the
        // microphone redrawn (#3030, same names as #2459's, so no call site
        // changed).
        "core.tag", "core.comment.open", "core.comment.link", "core.mic",
    ]

    private static var manifest: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // DesignSystemTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // DesignSystem
            .deletingLastPathComponent() // Core
            .deletingLastPathComponent() // Packages
            .deletingLastPathComponent() // repository root
            .appendingPathComponent("dev/symbols/family/manifest.json")
    }

    @Test func theListIsTheManifestsLots() throws {
        #expect(Self.names.count == 162, "the inventory's 158 drawings, the tag, the two open-comments glyphs (#3008) and the microphone")
        #expect(Set(Self.names).count == Self.names.count, "a name is listed twice")
        let json = try #require(
            try JSONSerialization.jsonObject(with: Data(contentsOf: Self.manifest)) as? [String: Any]
        )
        let glyphs = try #require(json["glyphs"] as? [[String: Any]])
        let lots = glyphs.filter { $0["lot"] != nil }.compactMap { $0["symbol"] as? String }
        #expect(lots == Self.names)
    }

    @Test(arguments: names)
    func bothFacesLoad(_ name: String) throws {
        let outline = try #require(AppSymbol(rawValue: name), "\(name) is not an AppSymbol case")
        let fill = try #require(AppSymbol(rawValue: name + ".fill"), "\(name).fill is not an AppSymbol case")
        #expect(outline.filled == fill && fill.outline == outline)
        for symbol in [outline, fill] {
            let image = try #require(
                UIImage.symbol(named: symbol.rawValue, configuration: AppSymbol.fixed(22)),
                "\(symbol.rawValue) does not load"
            )
            #expect(image.isSymbolImage)
            #expect(SymbolInk(image).area > 5, "\(symbol.rawValue) paints nothing: \(SymbolInk(image))")
            #expect(symbol.accessibilityLabel != symbol.rawValue, "\(symbol.rawValue) has no VoiceOver label")
        }
    }
}
