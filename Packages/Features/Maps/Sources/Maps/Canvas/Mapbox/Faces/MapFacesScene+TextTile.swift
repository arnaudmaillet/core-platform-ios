import CoreGraphics
import CoreModels
import DesignSystem
import QuartzCore
import UIKit

// A heard text post's tile on the faces (#2952): every text post whose words
// are known carries its tile (`MapTextTile`) as its shape at the first top
// tier — the face the map focuses — so the placement makes room for it as
// for the heard media, the face's springs morph the bubble into it, and the
// halo, the taps, VoiceOver and the hero read its outline as any face's. The words are one texture (`MapTextTileTexture`), the face grown
// furthest toward its tile wearing them, faded in over the end of its
// growth (`MapTextTileFade`).

/// A text post's words as the map knows them (#2952): the post's caption
/// and its voice, whose panel the tile wears (#2205).
///
/// ⚠️ THE VOICE, NEVER THE PANEL'S PICTURE (#3238). A picture is a new one
/// each time it is drawn, so no source was ever the same as the last, and
/// every voice post's panel was drawn again at each batch of posts: 7.9 s of
/// the main thread in a minute. The panel is drawn with the tile's words
/// (`MapFacesScene.drawVoicePanel`), for the faces about to show them.
struct MapTextTileSource: Equatable {
    let text: String
    var voice: PostVoice?

    var hasVoice: Bool { voice != nil }
}

/// The scene's tiles (#2952): the words by face, the tiles they make at the
/// screen's width, and the faces wearing the words now.
struct MapFacesTextTiles {
    var sources: [String: MapTextTileSource] = [:]
    var tiles: [String: MapTextTile] = [:]
    /// The faces wearing the words, slot by slot (`slots` at most), and how
    /// much of them shows, by face.
    var owners: [String] = []
    var shares: [String: Double] = [:]
    var targets: [String: Double] = [:]
    var lastStep: CFTimeInterval = 0
    /// The pictures being drawn ahead, by key.
    var drawing: Set<String> = []
    /// The rules, the body's size the app's (#2149).
    var rules = MapTextTile.Rules.shipped

    /// ⚠️ TWO FACES WEAR THEIR WORDS AT ONCE (#2982, r26, the owner's device
    /// recording 2026-12-17: one heard tile drawn as a plain white rounded
    /// rect, no text). One slot held the words of the face grown furthest
    /// toward its tile: when the heard face changes (the old one shrinking,
    /// the new one growing, both past the words' threshold), the tie went to
    /// whichever the dictionary listed first, and the other tile stood
    /// empty. The two faces grown furthest each wear their own.
    static let slots = 2

    /// The faces that wear their words, from each face's growth toward its
    /// tile (`MapTextTileFade.growth`, none at 0): the furthest grown first,
    /// the heard face first on a tie, then by id — never the dictionary's
    /// order. Pure.
    static func wearers(growths: [String: Double], heard: String?) -> [String] {
        let ranked = growths.filter { $0.value > 0 }.sorted { lhs, rhs in
            if lhs.value != rhs.value { return lhs.value > rhs.value }
            if (lhs.key == heard) != (rhs.key == heard) { return lhs.key == heard }
            return lhs.key < rhs.key
        }
        return Array(ranked.prefix(slots).map(\.key))
    }

    /// Whether the words still cross-fade (Reduce Motion): frames wanted.
    var isFading: Bool { shares.contains { abs($0.value - (targets[$0.key] ?? 0)) > 0.001 } }
}

extension MapFacesScene {
    /// `id`'s words (nil: none known, or not a text post): its tile follows.
    func setTextTile(_ source: MapTextTileSource?, for id: String) {
        guard source != textTiles.sources[id] else { return }
        textTiles.sources[id] = source
        refreshTextTiles(only: [id])
    }

    /// Every face's tile at the screen's width now (or `only` those).
    func refreshTextTiles(only ids: [String]? = nil) {
        guard heardWidth > 0 else { return }
        textTiles.rules.bodySize = Double(UIFont.defaultPointSize(for: .body))
        let now = CACurrentMediaTime()
        var reshaped: [String] = []
        for id in ids ?? Array(Set(textTiles.sources.keys).union(textTiles.tiles.keys)) {
            let tile = textTiles.sources[id].flatMap { source in
                MapTextTile.of(
                    source.text, hasVoice: source.hasVoice, hasSpeaker: soundOf?(id) == true,
                    screenWidth: heardWidth, rules: textTiles.rules, measure: MapTextTileType()
                )
            }
            textTiles.tiles[id] = tile
            if model.setTile(tile?.placement, for: id, at: now) { reshaped.append(id) }
        }
        guard !reshaped.isEmpty else { return }
        hold.touch(reshaped)
        dataChanged()
    }

    /// The tile `id` shows as the face the map focuses, if it is one.
    func textTile(of id: String) -> MapTextTile? {
        guard model.records[id]?.tier == .topFirst else { return nil }
        return textTiles.tiles[id]
    }

    /// One frame: the faces grown furthest toward their tiles wear their
    /// words (two at most, `MapFacesTextTiles.wearers`), each their share by
    /// its growth (`MapTextTileFade`). ⚠️ THEIR PICTURE IS THERE FROM THE
    /// GROWTH'S FIRST FRAME (the owner's device check, 2026-12-15: never a
    /// card grown empty, then its words in one frame): drawn ahead
    /// (`prepareTextTile`), else drawn here, at once, before the face has
    /// grown at all — the render binds it before it draws.
    func stepTextTile(at now: CFTimeInterval) {
        var growths: [String: Double] = [:]
        model.work.walk(textTiles.tiles.count)
        for (id, tile) in textTiles.tiles {
            guard let record = model.records[id], model.isDrawn(record), record.tier != nil else { continue }
            growths[id] = MapTextTileFade.growth(aspect: record.drawn.aspect, ratio: tile.ratio)
        }
        let owners = MapFacesTextTiles.wearers(growths: growths, heard: haloID ?? topIDs.first)
        let elapsed = textTiles.lastStep == 0 ? 0 : now - textTiles.lastStep
        textTiles.lastStep = now
        if owners != textTiles.owners {
            #if DEBUG
            if MapboxCanvas.logsTopThree {
                let tiers = topIDs.prefix(1).map { "\($0):\(model.records[$0]?.tier.map { "\($0)" } ?? "-")" }
                let grown = owners.map { "\($0):" + String(format: "%.2f", growths[$0] ?? 0) }
                print("MAPFACES text-tile owners=\(grown.joined(separator: ",")) first=\(tiers)")
            }
            #endif
            textTiles.owners = owners
            model.setTextOwners(owners)
        }
        var keys: [String?] = Array(repeating: nil, count: MapFacesTextTiles.slots)
        var uniform = SIMD4<Float>()
        for (slot, id) in owners.enumerated() {
            guard let tile = textTiles.tiles[id], let growth = growths[id] else { continue }
            let key = textTileKey(id, tile)
            if !renderer.textTile.holds(key) { drawTextTileNow(id, tile, key: key) }
            let target = renderer.textTile.holds(key) ? MapTextTileFade.text(growth: growth) : 0
            textTiles.targets[id] = target
            let share = MapTextTileFade.step(
                textTiles.shares[id] ?? 0, toward: target, elapsed: elapsed, reducesMotion: model.reduceMotion
            )
            textTiles.shares[id] = share
            keys[slot] = key
            // x, z the first slot's share and ratio; y, w the second's.
            uniform[slot] = Float(share)
            uniform[slot + 2] = Float(tile.ratio)
        }
        for id in textTiles.shares.keys where !owners.contains(id) {
            textTiles.shares[id] = nil
            textTiles.targets[id] = nil
        }
        renderer.textKeys = keys
        renderer.textUniform = uniform
    }

    /// `id`'s words drawn ahead, off the main thread (#2952): it is about to
    /// grow into its tile — the next heard face.
    func prepareTextTile(_ id: String) {
        guard let tile = textTiles.tiles[id] else { return }
        let key = textTileKey(id, tile)
        guard !renderer.textTile.holds(key), textTiles.drawing.insert(key).inserted else { return }
        let art = textTileArt(tile)
        let panel = voicePanel(of: id).map(SendableImage.init)
        Task { [weak self] in
            let pixels = await Task.detached(priority: .userInitiated) {
                art.draw(panel: panel?.image).flatMap { MapTextTilePixels.of($0, key: key) }
            }.value
            guard let self else { return }
            textTiles.drawing.remove(key)
            // Drawn at once meanwhile (the growth began first): kept.
            if let pixels, !renderer.textTile.holds(key) { renderer.textTile.store(pixels) }
        }
    }

    /// The panel of `id`'s voice, drawn now (nil: no voice).
    private func voicePanel(of id: String) -> CGImage? {
        textTiles.sources[id]?.voice.flatMap { drawVoicePanel?($0) }
    }

    /// The picture's key: the face, its tile, the appearance and the scale.
    private func textTileKey(_ id: String, _ tile: MapTextTile) -> String {
        "\(id)|\(tile.hashValue)|\(isDarkMap ? "d" : "l")|\(renderer.pixelsPerPoint)"
    }

    /// Whether the faces are on the dark map (their rim's colour).
    var isDarkMap: Bool { renderer.rimColor.x < 0.5 }

    private func textTileArt(_ tile: MapTextTile) -> MapTextTileArt {
        MapTextTileArt(
            tile: tile, inks: isDarkMap ? .dark : .light, scale: renderer.pixelsPerPoint, rules: textTiles.rules
        )
    }

    /// `id`'s tile picture drawn on the main thread, for this frame: its
    /// growth begins and none was drawn ahead.
    private func drawTextTileNow(_ id: String, _ tile: MapTextTile, key: String) {
        #if DEBUG
        let started = CACurrentMediaTime()
        defer {
            if MapboxCanvas.logsTopThree {
                let elapsed = (CACurrentMediaTime() - started) * 1000
                print(String(format: "MAPFACES text-tile drawn-now ms=%.1f", elapsed))
            }
        }
        #endif
        guard let image = textTileArt(tile).draw(panel: voicePanel(of: id)),
              let pixels = MapTextTilePixels.of(image, key: key) else { return }
        renderer.textTile.store(pixels)
    }

    /// The picture of the tile `id`'s face shows, cut to the face: the shader
    /// samples its middle (`MapTextTileArt.faceShare`).
    func textTilePicture(of id: String) -> UIImage? {
        guard let tile = textTile(of: id),
              let drawn = textTileArt(tile).draw(panel: voicePanel(of: id)) else { return nil }
        let whole = CGRect(x: 0, y: 0, width: drawn.width, height: drawn.height)
        let margin = (1 - MapTextTileArt.faceShare) / 2
        let face = whole.insetBy(dx: whole.width * margin, dy: whole.height * margin)
        return drawn.cropping(to: face).map { UIImage(cgImage: $0, scale: renderer.pixelsPerPoint, orientation: .up) }
    }
}
