import CoreModels
import EmoteKit
import UIKit
import VoiceKitUI

// A heard text post shows its first lines (#2952): the posts' words — the
// map warms the posts anyway for a tap, and reads their authors from them
// (`MapPostAuthors`) — reach their faces, whose tile grows out of the bubble
// when the map focuses one. A voice post's tile wears the shared voice panel
// (#2205) on top, under `-voice-posts` as every surface draws one.

extension MapsViewController {
    /// Every displayed text post's words, to its face.
    func applyTextTiles() {
        guard let mapbox = canvas as? MapboxCanvas, let authors = mvp.postAuthors else { return }
        for marker in displayed.values {
            guard let annotation = marker as? MapAnnotation, annotation.pin.isText else { continue }
            let post = authors.author(of: annotation.pin.postID)
            mapbox.setTextTile(post.flatMap { post in
                Self.textTileSource(of: post, pin: annotation.pin, showsVoice: VoicePostDisplay.areDrawn) {
                    voicePanelPicture($0)
                }
            }, for: marker)
        }
    }

    /// What `post`'s tile shows: its words, and its voice's panel when its
    /// pin wears the voice's mark — the question every marker asks (#3045,
    /// `MapPin.wearsVoiceMark(showsVoice:)`, voice posts drawn or not); nil
    /// with neither. `panel` draws the voice's panel. Pure but for it.
    static func textTileSource(
        of post: MapPostAuthor, pin: MapPin, showsVoice: Bool, panel: (PostVoice) -> CGImage?
    ) -> MapTextTileSource? {
        let voice = pin.wearsVoiceMark(showsVoice: showsVoice) ? post.voice ?? pin.voice : nil
        guard voice != nil || !MapTextTile.paragraphs(of: post.caption).isEmpty else { return nil }
        return MapTextTileSource(text: tileWords(post.caption), hasVoice: voice != nil, panel: voice.flatMap(panel))
    }

    /// A caption as the tile writes it: each house emote's `:code:` as the
    /// glyph a label draws for it (`Emote.glyph`) — the tile's words are a
    /// picture, not a view that animates them.
    static func tileWords(_ caption: String) -> String {
        var words = ""
        var cursor = caption.startIndex
        for match in EmoteParser.matches(in: caption) where match.isCode {
            words += caption[cursor..<match.range.lowerBound]
            words += match.emote.glyph
            cursor = match.range.upperBound
        }
        return words + caption[cursor...]
    }

    /// The shared voice panel at rest (#2205), as a picture the tile's art
    /// draws: the same view a post's card shows, never bound to a player —
    /// the map plays the voice as the heard face's sound (#2952).
    private func voicePanelPicture(_ voice: PostVoice) -> CGImage? {
        let rules = MapTextTile.Rules.shipped
        let width = CGFloat(MapTextTile.column(screenWidth: Double(view.bounds.width), rules: rules))
        guard width > 0 else { return nil }
        let panel = VoiceView(size: .compact)
        panel.overrideUserInterfaceStyle = traitCollection.userInterfaceStyle
        panel.configure(VoiceView.State(levels: voice.waveform.isEmpty ? nil : voice.waveform, duration: voice.duration))
        panel.frame = CGRect(x: 0, y: 0, width: width, height: CGFloat(rules.voicePanel))
        panel.setNeedsLayout()
        panel.layoutIfNeeded()
        let format = UIGraphicsImageRendererFormat()
        format.scale = traitCollection.displayScale
        var picture: CGImage?
        traitCollection.performAsCurrent {
            picture = UIGraphicsImageRenderer(bounds: panel.bounds, format: format).image { context in
                panel.layer.render(in: context.cgContext)
            }.cgImage
        }
        return picture
    }
}
