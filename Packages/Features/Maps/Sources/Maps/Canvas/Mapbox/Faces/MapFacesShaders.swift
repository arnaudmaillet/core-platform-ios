import DesignSystem
import Foundation
import Metal
import QuartzCore

/// The faces' Metal source (#2628), compiled at run time and prewarmed.
///
/// ⚠️ NOT A `.metal` FILE: a package's `.metal` resource compiles into every
/// configuration, Release included, where no Mapbox map exists — and it
/// needs the Metal toolchain on the hosted Xcode 26 runner, which no run has
/// proven. The source compiles in DEBUG only, off the main thread, as soon as
/// the canvas is made (`MapFacesShaderCache.prewarm`): the 126 ms compile the
/// spike measured on its first frame (#2626) is paid before the style loads.
///
/// `projectAnchor` is the ONE projection: `MapFacesFrame.project` is its
/// Swift twin and `MapFacesShaderMath` its float arithmetic, line for line.
enum MapFacesShaders {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct FaceInstance {
        float2 mercHi; float2 mercLo; float4 ecef;
        float2 offset; float scale; float size;
        float alpha; float dot; uint cell; uint badge;
        uint flags; float rim; uint sheet; float sheetRate;
        float aspect; float content; float mark; float markShare; float speaker;
    };

    struct FaceUniforms {
        float4 mBase; float4 mCol0; float4 mCol1;
        float4 gBase; float4 gCol0; float4 gCol1; float4 gCol2;
        float4 eye; float4 centre; float4 ecCentre; float4 view; float4 misc; float4 rim; float4 clock;
        float4 tilt; float4 live; float4 halo; float4 picture; float4 text;
    };

    struct Projected { float4 clip; float visible; };

    // Mercator relative to the camera's centre (hi/lo, the nearest world
    // copy), mixed with the globe by the transition phase as in Mapbox's
    // custom-layer example, and the horizon's fade.
    static Projected projectAnchor(float2 mercHi, float2 mercLo, float3 ecef, FaceUniforms u) {
        float2 d = (mercHi - u.centre.xy) + (mercLo - u.centre.zw);
        d.x -= round(d.x);
        float4 clip = u.mBase + u.mCol0 * d.x + u.mCol1 * d.y;
        float visible = 1.0;
        float phase = u.view.w;
        if (phase > 0.0) {
            float3 de = ecef - u.ecCentre.xyz;
            float4 globe = u.gBase + u.gCol0 * de.x + u.gCol1 * de.y + u.gCol2 * de.z;
            clip = mix(clip, globe, phase);
            float c = dot(normalize(ecef), u.eye.xyz);
            visible = smoothstep(u.eye.w, u.eye.w + u.misc.x, c);
        }
        if (clip.w <= 0.0) { visible = 0.0; }
        Projected p; p.clip = clip; p.visible = visible;
        return p;
    }

    struct VOut {
        float4 position [[position]];
        float2 local;
        float radiusPx;
        float rimPx;
        float alpha;
        float dotMix;
        float2 uvOrigin;
        float2 badgeOrigin;
        uint page [[flat]];
        uint badgePage [[flat]];
        uint flags [[flat]];
        uint cell [[flat]];
        uint badge [[flat]];
        uint sheet [[flat]];
        float sheetRate [[flat]];
        // The right tip of the mark's cut (#2756, `AvatarMarkCut.Tip`): its
        // arc's centre, the directions to its contacts, its radius, the rim.
        float2 tipCentre [[flat]];
        float2 tipToOutline [[flat]];
        float2 tipToCut [[flat]];
        float tipRadius [[flat]];
        float tipInset [[flat]];
        // Its half width and half height in its radii (#2785: a top face at
        // its media's shape, at its square's area; (1, 1) a square), and the
        // shape its picture was drawn at.
        float2 box [[flat]];
        float content [[flat]];
        // Its round badge (#3046, `AvatarMarkCut.roundMark`), in its radii:
        // its centre below its bottom, its radius (0: none), the gap round
        // it; and how much of its picture shows (`markShare`).
        float markY [[flat]];
        float markR [[flat]];
        float markGap [[flat]];
        float markShare [[flat]];
        // The heard face's speaker in its badge (#3070,
        // `MapFacesModel.speakerShare(of:)`): how much of its glyph shows.
        float speaker [[flat]];
    };

    // Room around the disc, in radii. (It held the corner badge and a soft
    // shadow until #2756 and #2670; the quad keeps its size, so nothing moves.)
    constant float kMargin = 1.45;
    // The round badge cut into a face (#3046, `AvatarMarkCut.roundMark`):
    // its centre's offset below the face's bottom, its gap and its tips'
    // rounding, over its diameter; the tip's least rounding in pixels; its
    // ground, #48484A.
    constant float kRoundOutward = \(Double(AvatarMarkCut.roundOutward));
    constant float kRoundGap = \(Double(AvatarMarkCut.roundGapShare));
    constant float kRoundTip = \(Double(AvatarMarkCut.roundTipShare));
    // The room an icon makes for the badge's cut (#3071, `MapFaceIconRoom`):
    // the line it shrinks toward, its lowest point, its least scale.
    constant float3 kIconRoom = float3(\(MapFaceIconRoom.top), \(MapFaceIconRoom.bottom), \(MapFaceIconRoom.least));
    constant float kMarkMinTipPx = \(Double(AvatarMarkCut.minimumTipPixels));
    constant float3 kMarkGround = float3(\(MapFaceBadge.ground.red), \(MapFaceBadge.ground.green), \(MapFaceBadge.ground.blue));
    // An icon's disc: how far the blurred map leans to the appearance's
    // ground (`MapFacesBackdrop.tint`).
    constant float kBackdropTint = \(MapFacesBackdrop.tint);
    constant uint kNoCell = 4294967295u; // `MapFaceInstance.noCell`
    // How much a pressed face's picture dims (#2773).
    constant float kPressedDim = \(MapFaceInstance.pressedDim);
    // A texel of an atlas cell and of a sheet's frame (`pictureUV`).
    constant float2 kCellEdge = float2(1.0 / \(MapFacesAtlas.cell), 1.0 / \(MapFacesSheets.cell));
    // A bubble growing into its text tile (#2952, `MapTextTileFade.icon`):
    // its icon whole up to this width over height, gone past the next.
    constant float2 kIconFade = float2(\(MapTextTileFade.iconFrom), \(MapTextTileFade.iconTo));
    // The heard face's halo (#2769): its reach off the outline and its
    // strength, at rest and at its pulse's top (points); its gradient's ends.
    constant float2 kHaloReach = float2(\(MapFaceHalo.restReach), \(MapFaceHalo.fullReach));
    constant float2 kHaloOpacity = float2(\(MapFaceHalo.restOpacity), \(MapFaceHalo.fullOpacity));
    constant float3 kHaloStart = float3(\(MapFaceHalo.start.x), \(MapFaceHalo.start.y), \(MapFaceHalo.start.z));
    constant float3 kHaloEnd = float3(\(MapFaceHalo.end.x), \(MapFaceHalo.end.y), \(MapFaceHalo.end.z));
    // The reticle's ring as it hands over to the heard face (#3073,
    // `MapReticleBlend`): its centre line's radius, its width, its opacity.
    constant float3 kReticleRing = float3(
        \(MapReticleBlend.ringRadius), \(MapReticleBlend.ringWidth), \(MapReticleBlend.opacity)
    );

    static float2 cellOrigin(uint cell, FaceUniforms u) {
        uint perRow = uint(u.misc.z);
        uint inPage = cell % uint(u.misc.w);
        return float2(float(inPage % perRow), float(inPage / perRow)) * u.misc.y;
    }

    // The signed distance to an ellipse of radii `r` about the origin: iq's
    // gradient-normalised estimate. `AvatarMarkCut.ellipseDistance`'s twin.
    static float markEllipse(float2 p, float2 r) {
        float k0 = length(p / r);
        float k1 = length(p / (r * r));
        if (k1 < 1e-9) { return -min(r.x, r.y); }
        return k0 * (k0 - 1.0) / k1;
    }

    // The corner a face's flags carry (`MapFaceInstance.Flags.corner(of:)`).
    static float faceCorner(uint flags) { return 1.0 - float(flags >> 16) / 65535.0; }

    // A face's half width and half height, in its radii, at `aspect` (its
    // width over its height) and its square's area (#2785,
    // `MapFaceAspect.halves`).
    static float2 faceHalf(float aspect) {
        if (aspect == 1.0) { return float2(1.0); }
        float root = sqrt(max(aspect, 1e-4));
        return float2(root, 1.0 / root);
    }

    // The UV scale a picture of `content` (width over height) fills a face
    // of `face` at: cropped evenly on its long side (#2785).
    // `MapFaceAspect.fill`'s twin.
    static float2 fillScale(float face, float content) {
        if (face <= 0.0 || content <= 0.0) { return float2(1.0); }
        return face < content ? float2(face / content, 1.0) : float2(1.0, content / face);
    }

    // A picture, -1…1 across the face (already filled), in its texture's UV:
    // its WHOLE aspect-fill, the crop a hero card draws on the face's rect.
    // It read the middle 96 % (`0.5 ± 0.48`): every face drew its picture
    // 4 % larger than the card, a zoom at each hand-off (2026-12-18). A
    // packed cell stops `edge` short of its sides, under the rim.
    static float2 pictureUV(float2 filled, float edge) {
        return clamp(0.5 + filled * 0.5, edge, 1.0 - edge);
    }

    // The outline's exponent for a corner the flags carry: 2, the circle,
    // to the tile's (`MapFaceShape.exponent(corner:)`).
    static float faceExponent(float corner) {
        float t = clamp((1.0 - corner) / (1.0 - \(MapFaceShape.squareCorner)), 0.0, \(MapFaceShape.maxCornerStep));
        return 2.0 + (\(MapFaceShape.tileExponent) - 2.0) * t;
    }

    // The point of the outline at `angle` on its bottom-right corner, and
    // its outward normal: the tile of the face's short side, moved out to
    // the corner of a face `box` radii wide and tall (#2785; (1, 1) the plain tile).
    static void outlinePoint(float angle, float n, float2 box, thread float2 &b, thread float2 &normal) {
        float2 d = float2(cos(angle), sin(angle));
        float g = pow(pow(abs(d.x), n) + pow(abs(d.y), n), 1.0 / n);
        float2 unit = d / g;
        float2 gr = float2(unit.x < 0.0 ? -1.0 : 1.0, unit.y < 0.0 ? -1.0 : 1.0) * pow(abs(unit), float2(n - 1.0));
        normal = gr / max(length(gr), 1e-9);
        float s = min(box.x, box.y);
        b = s * unit + (box - s);
    }

    // The point of the bottom-right edge `walked` along it from its right
    // end: the corner's quarter by angle (0…π/2), then a wide face's flat
    // bottom in toward the axis by length, `run` long (#3072).
    // `AvatarMarkCut.bottomPoint`'s twin.
    static void bottomPoint(float walked, float n, float2 box, float run, thread float2 &b, thread float2 &normal) {
        if (walked <= 1.5707963) { outlinePoint(walked, n, box, b, normal); return; }
        b = float2(run - (walked - 1.5707963), box.y);
        normal = float2(0.0, 1.0);
    }

    // The right tip of the badge's cut: the last place, walking the edge
    // from its right end round the corner and, on a wide face, along its
    // flat bottom (#3072: the tip stopped at the corner, and the cut took the
    // whole run), where a circle of `r` fits between the picture's edge
    // (`inset` inside the outline) and the cut, on a face `box` radii wide
    // and tall whose round badge of radius `markR` is centred at `markY`,
    // `gap` round it. `AvatarMarkCut.tip(…mark:)`'s twin, line for line.
    static void markTip(float n, float r, float inset, float2 box, float markY, float markR, float gap,
                        thread float2 &centre, thread float2 &toOutline, thread float2 &toCut) {
        float run = max(box.x - min(box.x, box.y), 0.0);
        float clear = 0.0;
        float inside = 1.5707963 + run;
        float2 b; float2 normal;
        for (int i = 0; i < 32; i++) {
            float middle = 0.5 * (clear + inside);
            bottomPoint(middle, n, box, run, b, normal);
            float2 c = b - (inset + r) * normal;
            if (length(c - float2(0.0, markY)) - markR - gap > r) { clear = middle; } else { inside = middle; }
        }
        bottomPoint(clear, n, box, run, b, normal);
        centre = b - (inset + r) * normal;
        float2 m = centre - float2(0.0, markY);
        toOutline = normal;
        toCut = -m / max(length(m), 1e-9);
    }

    vertex VOut faceVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                           constant FaceInstance *instances [[buffer(0)]],
                           constant FaceUniforms &u [[buffer(1)]]) {
        FaceInstance f = instances[iid];
        VOut o;
        float2 corner = float2((vid & 1u) ? 1.0 : -1.0, (vid & 2u) ? 1.0 : -1.0);
        Projected p = projectAnchor(f.mercHi, f.mercLo, f.ecef.xyz, u);
        float alpha = f.alpha * p.visible;
        // ⚠️ THE QUAD COVERS THE FACE'S BOX (#2952): a text tile is ~3:1,
        // its half width ~1.7 radii, past the margin a square or a 4:5 face
        // fits in — clipped there, its sides were cut square. And its badge,
        // which hangs below it (#3046): down to the badge's bottom.
        o.box = faceHalf(f.aspect);
        float radiusFlat = f.size * 0.5 * f.scale;
        float markD = (f.mark > 0.0 && radiusFlat > 0.0) ? f.mark / radiusFlat : 0.0;
        o.markR = 0.5 * markD;
        o.markY = o.box.y + kRoundOutward * markD;
        o.markGap = kRoundGap * markD;
        o.markShare = f.markShare;
        o.speaker = f.speaker;
        float2 margin = max(float2(kMargin), o.box + (kMargin - 1.0));
        if (markD > 0.0) { margin.y = max(margin.y, o.markY + o.markR + 0.15); }
        o.local = corner * margin;
        o.flags = f.flags;
        o.cell = f.cell;
        o.badge = f.badge;
        o.sheet = f.sheet;
        o.sheetRate = f.sheetRate;
        o.alpha = alpha;
        o.dotMix = f.dot;
        // A tilted camera (#2668): smaller in the distance, never bigger
        // than flat (`MapFacesFrame.perspectiveScale`). The offset stays in
        // points: the placement's room, which the face never outgrows.
        float persp = (u.tilt.x > 0.5 && p.clip.w > 0.0) ? min(1.0, 0.5 + 0.5 * u.mBase.w / p.clip.w) : 1.0;
        float radiusPt = f.size * 0.5 * f.scale * persp;
        o.radiusPx = radiusPt * u.view.z;
        o.rimPx = f.rim * u.view.z;
        uint perPage = uint(u.misc.w);
        o.page = f.cell == kNoCell ? 0u : f.cell / perPage;
        o.uvOrigin = f.cell == kNoCell ? float2(0.0) : cellOrigin(f.cell, u);
        o.badgePage = f.badge == kNoCell ? 0u : f.badge / perPage;
        o.badgeOrigin = f.badge == kNoCell ? float2(0.0) : cellOrigin(f.badge, u);
        o.content = f.content;
        o.tipCentre = float2(0.0); o.tipToOutline = float2(1.0, 0.0); o.tipToCut = float2(-1.0, 0.0);
        o.tipRadius = kRoundTip * markD; o.tipInset = 0.0;
        if (markD > 0.0 && o.radiusPx > 0.0) {
            // The tip's least rounding is in pixels: the smallest faces keep
            // round tips (#2756) — never past the badge's radius, so a cut
            // closing to nothing closes (#3072).
            o.tipRadius = max(kRoundTip * markD, min(kMarkMinTipPx / o.radiusPx, 0.5 * markD));
            o.tipInset = o.rimPx / o.radiusPx;
            markTip(faceExponent(faceCorner(f.flags)), o.tipRadius, o.tipInset, o.box, o.markY, o.markR, o.markGap,
                    o.tipCentre, o.tipToOutline, o.tipToCut);
        }
        // A hidden face (its twin flies in its place) is culled; its halo
        // fades out in the halo's own pass (#2773, #2792).
        if ((f.flags & 1u) != 0u || alpha <= 0.002 || radiusPt <= 0.05) {
            o.position = float4(2.0, 2.0, 2.0, 1.0); // outside the clip volume: culled
            return o;
        }
        float2 offsetPt = f.offset + corner * radiusPt * margin;
        float4 clip = p.clip;
        clip.x += offsetPt.x * 2.0 / u.view.x * clip.w;
        clip.y -= offsetPt.y * 2.0 / u.view.y * clip.w;
        clip.z = 0.5 * clip.w; // a billboard: no depth of its own
        o.position = clip;
        return o;
    }

    // One disc's coverage at signed distance `dpx` (pixels) from its edge.
    static float coverage(float dpx) { return clamp(0.5 - dpx, 0.0, 1.0); }

    // The signed distance to the face's outline, in its radii: the app's
    // rounded tile (#2673), the super-ellipse |x|^n + |y|^n = 1 whose
    // exponent the corner sets (2, the circle, at a corner of 1; the tile's
    // \(MapFaceShape.tileExponent) at the square's \(MapFaceShape.squareCorner)),
    // divided by its gradient so the rim stays one width all round.
    // `MapFaceShape.outlineDistance` is its Swift twin, line for line.
    static float outline(float2 p, float corner) {
        float t = clamp((1.0 - corner) / (1.0 - \(MapFaceShape.squareCorner)), 0.0, \(MapFaceShape.maxCornerStep));
        float n = 2.0 + (\(MapFaceShape.tileExponent) - 2.0) * t;
        float2 a = abs(p);
        if (n < 2.0001) { return length(p) - 1.0; }
        float g = pow(pow(a.x, n) + pow(a.y, n), 1.0 / n);
        if (g < 1e-4) { return -1.0; }
        float2 grad = pow(a / g, float2(n - 1.0));
        return (g - 1.0) / max(length(grad), 1e-4);
    }

    // The same on a face `box` radii wide and tall (#2785): the tile of its
    // short side, run straight along its long one — never stretched.
    // `MapFaceShape.outlineDistance(…halfWidth:halfHeight:)`'s twin.
    static float outlineBox(float2 p, float corner, float2 box) {
        if (box.x == 1.0 && box.y == 1.0) { return outline(p, corner); }
        float s = max(min(box.x, box.y), 1e-4);
        float2 q = max(abs(p) - (box - s), float2(0.0));
        return s * outline(q / s, corner);
    }


    // The face's picture less the badge's cut: the picture's edge (`face`,
    // the outline's distance plus the rim) outside the round badge grown by
    // its gap, and in each tip's corner — the sector between its arc's
    // contacts — the arc itself, tangent to both: no point, and nothing of
    // the face left below the tips (#2756, #3046).
    // `AvatarMarkCut.cutDistance(…mark:)`'s twin.
    static float markCut(float2 p, float face, float2 centre, float2 toOutline, float2 toCut, float r,
                         float markY, float markR, float gap) {
        float plain = max(face, -(length(p - float2(0.0, markY)) - markR - gap));
        float2 w = float2(abs(p.x), p.y) - centre;
        float turn = toOutline.x * toCut.y - toOutline.y * toCut.x;
        float fromOutline = (toOutline.x * w.y - toOutline.y * w.x) * turn;
        float intoCut = (w.x * toCut.y - w.y * toCut.x) * turn;
        // ⚠️ NO CORNER, NO TIP (PR #3082's captures, 2026-12-21: a soundless
        // heard text bubble blanked for 2–5 frames as it grew). A closing
        // badge that no longer reaches the picture sends `markTip`'s walk to
        // the axis, where, in floats, the tip's two directions are one: every
        // point passed the sector's test and the face shrank to the tip's
        // circle. With no corner between them the cut is the plain one.
        if (fromOutline < 0.0 || intoCut < 0.0 || abs(turn) < 1e-6) { return plain; }
        return length(w) - r;
    }

    // Where the icon is read for the point `p` of its face: itself with no
    // cut near it, else through its scale and shift. `MapFaceIconRoom`'s twin.
    static float2 iconRoom(float2 p, float2 box, float markY, float markR, float gap) {
        if (markR <= 0.0) { return p; }
        float side = min(box.x, box.y);
        float cutTop = (markY - markR - gap) / side;
        float scale = clamp((cutTop + kIconRoom.x) / (kIconRoom.y + kIconRoom.x), kIconRoom.z, 1.0);
        return float2(p.x, p.y - kIconRoom.x * (scale - 1.0) * side) / scale;
    }

    // The icon of a bubble wider than its cell, `p` in the cell's halves: the
    // resting face's read, nothing past the cell. ⚠️ SAMPLED OUTSIDE ANY
    // BRANCH: inside one its gradient breaks at the cell's sides, and a
    // coarse level drew a hairline down each (#3071).
    static float4 growingIcon(float2 p, float2 origin, uint page, float cell, texture2d_array<float> atlas, sampler s) {
        float4 pic = atlas.sample(s, origin + pictureUV(p, kCellEdge.x) * cell, page);
        return max(abs(p.x), abs(p.y)) <= 1.0 ? pic : float4(0.0);
    }

    // The speaker's glyph at `l` across its disc (-1…1, y down), 0…1
    // (#3070, `MapSpeakerGlyphs`): the sound on's tile, cross-fading to the
    // muted one's by `muted`.
    static float speakerGlyph(float2 l, texture2d<float> glyphs, sampler s, float muted) {
        float2 uv = clamp(l, -1.0, 1.0) * 0.5 + 0.5;
        float on = glyphs.sample(s, float2(uv.x * 0.5, uv.y)).r;
        float off = glyphs.sample(s, float2(0.5 + uv.x * 0.5, uv.y)).r;
        return mix(on, off, clamp(muted, 0.0, 1.0));
    }

    // A top face's sheet (#2637): the frame by time, from its slot's grid
    // (`MapFaceSheetCode`, `MapFacesSheets`). `local` is already filled into
    // the face's shape (#2785): -1…1 across the cell.
    static float3 sheetFrame(uint sheet, float rate, float2 local, texture2d_array<float> sheets,
                             sampler s, FaceUniforms u) {
        uint count = max((sheet >> 8) & 0xFFu, 1u);
        uint frame = (uint(floor(u.clock.x * rate)) + (sheet >> 16)) % count;
        uint perRow = uint(u.clock.w);
        float2 origin = float2(float(frame % perRow) * u.clock.y, float(frame / perRow) * u.clock.z);
        float2 uv = origin + pictureUV(local, kCellEdge.y) * u.clock.yz;
        return sheets.sample(s, uv, sheet & 0xFFu).rgb;
    }

    // The heard face's live frame (#2769, `MapFacesLive`): aspect-filled in
    // the face's shape as a cell is (#2785: `local` across the face, -1…1,
    // `face` its width over its height, the frame's own `u.live.w`), from
    // the decoder's luma and chroma planes (BT.709, video or full range) or
    // a BGRA frame.
    //
    // ⚠️ A BGRA FRAME SAMPLES IN RGB ORDER (#2950, the owner's device
    // 2026-12-15: a composed clip's live picture turned its blue sky orange
    // and its red arrow blue at each step): a `bgra8Unorm` texture is read
    // back as r, g, b, a whatever its bytes' order. It was swizzled `.bgr`
    // once more, red and blue swapped against the cover beside it.
    static float3 liveFrame(float2 local, float face, texture2d<float> luma, texture2d<float> chroma, sampler s,
                            FaceUniforms u) {
        float2 uv = pictureUV(local * fillScale(face, u.live.w), 0.0);
        if (u.live.x > 2.5) { return luma.sample(s, uv).rgb; }
        float y = luma.sample(s, uv).r;
        float2 c = chroma.sample(s, uv).rg;
        if (u.live.x < 1.5) {
            y = (y - 16.0 / 255.0) * (255.0 / 219.0);
            c = (c - 128.0 / 255.0) * (255.0 / 224.0);
        } else {
            c = c - 128.0 / 255.0;
        }
        float3 rgb = float3(y + 1.5748 * c.y, y - 0.1873 * c.x - 0.4681 * c.y, y + 1.8556 * c.x);
        return clamp(rgb, 0.0, 1.0);
    }

    // The live face's picture over `before`, the cell's or sheet's (#2769):
    // its sharp cover (#2811, BGRA, read in RGB order as a frame is), then
    // its clip's frame over that, cross-fading in as the first is ready
    // (#2950, `u.picture.x`) — never cut in.
    static float3 livePicture(float3 before, float2 local, float face, texture2d<float> luma,
                              texture2d<float> chroma, texture2d<float> still, sampler s, FaceUniforms u) {
        float3 picture = before;
        if (u.picture.y > 0.5) {
            picture = still.sample(s, pictureUV(local * fillScale(face, u.picture.z), 0.0)).rgb;
        }
        if (u.live.x > 0.5) {
            picture = mix(picture, liveFrame(local, face, luma, chroma, s, u), u.picture.x);
        }
        return picture;
    }


    // A text tile's words over `picture` (#2952), `text` x their share, y
    // the tile's ratio. Fitted, never cropped: a face not yet at its tile's
    // ratio shows all its words a little smaller, the ground (the picture's
    // clamped edge) round them — never a letter cut at its sides.
    static float3 tileWords(float3 picture, float2 across, float faceAspect, float2 text, texture2d<float> words,
                            sampler s) {
        float2 fit = faceAspect < text.y ? float2(1.0, text.y / faceAspect) : float2(faceAspect / text.y, 1.0);
        return mix(picture, words.sample(s, 0.5 + across * 0.48 * fit).rgb, text.x);
    }

    fragment float4 faceFragment(VOut in [[stage_in]],
                                 texture2d_array<float> atlas [[texture(0)]],
                                 texture2d_array<float> sheets [[texture(1)]],
                                 sampler s [[sampler(0)]],
                                 constant FaceUniforms &u [[buffer(1)]],
                                 texture2d<float> backdrop [[texture(2)]],
                                 constant float &hasBackdrop [[buffer(2)]],
                                 texture2d<float> liveLuma [[texture(3)]],
                                 texture2d<float> liveChroma [[texture(4)]],
                                 texture2d<float> liveStill [[texture(5)]],
                                 texture2d<float> textTile [[texture(6)]],
                                 texture2d<float> textTileSecond [[texture(7)]],
                                 texture2d<float> speakerGlyphs [[texture(8)]]) {
        // The face's outline: its circle, or its rounded square (#2648). The
        // dot stays a circle (`dpx`).
        float corner = faceCorner(in.flags);
        float r = length(in.local);
        float dpx = (r - 1.0) * in.radiusPx;
        // A top face at its media's shape (#2785): its rounded rectangle.
        float dpxFace = outlineBox(in.local, corner, in.box) * in.radiusPx;
        float aDisc = coverage(dpxFace);
        // No shadow behind a face or a dot (#2670, the owner, 2026-12-02):
        // nothing is drawn outside it.

        // The face: a rim, the picture inside it — less the round badge's
        // cut on a badged face (#3046), its rim round the picture less the
        // cut and the map in the cut, as the row's shows the glass: a real
        // cut, never a badge laid over the face (`MapFaceRim`). A bare face
        // (an icon's) has no rim: the map shows round it and in the cut.
        bool marked = in.markR > 0.0;
        float inside = coverage(dpxFace + in.rimPx);
        float dCut = dpxFace + in.rimPx;
        if (marked) {
            float edge = outlineBox(in.local, corner, in.box) + in.tipInset;
            dCut = markCut(in.local, edge, in.tipCentre, in.tipToOutline, in.tipToCut, in.tipRadius, in.markY,
                           in.markR, in.markGap) * in.radiusPx;
            inside = coverage(dCut);
        }
        // The rim's colour — the pressed face's too (#2773: the rim never
        // turns dark at a tap; the pressed face dims its picture instead,
        // below). An icon's disc
        // (#2756, the owner 2026-12-06): the map behind, blurred, leaning a
        // quarter of the way to it. With no backdrop (an unreadable
        // drawable), the old opaque light grey.
        bool bare = (in.flags & 8u) != 0u;
        float3 tint = u.rim.rgb;
        float3 disc = float3(0.96, 0.96, 0.97);
        if (hasBackdrop > 0.5) {
            float2 screen = in.position.xy / float2(u.view.x * u.view.z, u.view.y * u.view.z);
            disc = mix(backdrop.sample(s, screen).rgb, tint, kBackdropTint);
        }
        // A text post's bubble (#2925): its icon on the ground, not the map.
        bool bubble = (in.flags & 128u) != 0u;
        if (bubble) { disc = tint; }
        float3 picture = float3(0.78, 0.78, 0.80);
        // Across the face, -1…1 on each side, then filled from the shape its
        // picture was drawn at (#2785): a square face shows the centre square
        // of a 4:5 cell, a 4:5 face all of it.
        float2 across = in.local / in.box;
        float faceAspect = in.box.x / in.box.y;
        float2 filled = across * fillScale(faceAspect, in.content);
        // An emoji or the bubble's glyph makes room for the badge (#3071).
        float2 icon = (bare || bubble) ? iconRoom(in.local, in.box, in.markY, in.markR, in.markGap) : in.local;
        if (in.cell != kNoCell && bubble && in.box.x != in.box.y) {
            // A bubble growing into its text tile (#2952): its icon keeps its
            // size on the face's short side, centred — never stretched — and
            // fades out as the face widens (`MapTextTileFade.icon`).
            float4 pic = growingIcon(icon / min(in.box.x, in.box.y), in.uvOrigin, in.page, u.misc.y, atlas, s);
            pic *= 1.0 - smoothstep(kIconFade.x, kIconFade.y, max(faceAspect, 1.0 / faceAspect));
            picture = pic.rgb + disc * (1.0 - pic.a);
        } else if (in.cell != kNoCell) {
            float2 uv = in.uvOrigin + pictureUV(icon / in.box * fillScale(faceAspect, in.content), kCellEdge.x) * u.misc.y;
            float4 pic = atlas.sample(s, uv, in.page);
            picture = pic.rgb + disc * (1.0 - pic.a);
        }
        // A text tile's words over its bubble (#2952), faded in over the end
        // of its growth (`MapTextTileFade.text`): the first slot's by
        // `u.text.xz`, the second's by `u.text.yw` (#2982, r26).
        if ((in.flags & 256u) != 0u) {
            picture = tileWords(picture, across, faceAspect, u.text.xz, textTile, s);
        } else if ((in.flags & 512u) != 0u) {
            picture = tileWords(picture, across, faceAspect, u.text.yw, textTileSecond, s);
        }
        if (in.sheet != kNoCell) {
            picture = sheetFrame(in.sheet, in.sheetRate, filled, sheets, s, u);
        }
        if ((in.flags & 16u) != 0u) {
            picture = livePicture(picture, across, faceAspect, liveLuma, liveChroma, liveStill, s, u);
        }
        if ((in.flags & 4u) != 0u) { picture *= 0.55; }
        // Pressed (#2773): the picture dims, as a pressed cell does; the rim
        // keeps its colour.
        if ((in.flags & 2u) != 0u) { picture *= kPressedDim; }
        float aFace = bare ? inside * aDisc : (marked ? coverage(dCut - in.rimPx) * aDisc : aDisc);
        float4 face = float4((bare ? picture : mix(tint, picture, inside)) * aFace, aFace);

        // The hollow dot: a white ring with a dark hairline round it.
        float ringPx = max(in.rimPx, 1.0);
        float outer = coverage(dpx);
        float hole = coverage(dpx + ringPx);
        float ringA = outer * (1.0 - hole);
        float edge = coverage(dpx - 0.5 * u.view.z) * (1.0 - outer);
        float4 dotColor = float4(float3(1.0) * ringA, ringA) + float4(0.0, 0.0, 0.0, 0.35 * edge);

        float4 color = mix(face, dotColor, in.dotMix);
        // The bubble's hairline, just outside it (#2925) — round its cut too
        // (#3072): the edge the fill and its rim follow, never the uncut one.
        if (bubble) {
            float outer = marked ? max(dCut - in.rimPx, dpxFace) : dpxFace;
            float hair = coverage(outer - 0.5 * u.view.z) * (1.0 - coverage(outer)) * (1.0 - in.dotMix);
            color += float4(0.0, 0.0, 0.0, 0.14 * hair);
        }
        // ⚠️ NO HALO HERE (#2792, the owner on the device 2026-12-08): the
        // halo is ONE component, its own pass among the faces, travelling
        // or at rest (`handoffFragment`, `MapHaloHandoffUniforms.resting`).
        // Drawn here too, the travelling halo handed over to this one as it
        // landed — another glow, pulse and edge: the landing jumped.

        // The badge (#3046): ONE opaque disc, centred below the face's
        // bottom edge (a rectangle's too, #2785), its picture a second atlas
        // lookup — the author's avatar, the kind's glyph on its ground, or
        // both — fading to the mark's ground as the face grows into the heard
        // look (`markShare`), the speaker's seat. It goes as the face turns
        // into a dot.
        if (marked && in.dotMix < 0.999) {
            float2 m = in.local - float2(0.0, in.markY);
            float aMark = coverage((length(m) - in.markR) * in.radiusPx) * (1.0 - in.dotMix);
            float3 art = kMarkGround;
            if (in.badge != kNoCell) {
                float2 bl = m / in.markR;
                float3 cell = atlas.sample(s, in.badgeOrigin + (clamp(bl, -1.0, 1.0) * 0.48 + 0.5) * u.misc.y,
                                           in.badgePage).rgb;
                art = mix(kMarkGround, cell, in.markShare);
            }
            // The heard face's speaker (#3070): its glyph IN the badge, on
            // the cut's own ground — one object, which moves, scales and
            // fades with its face to the end, never a disc laid over it.
            if (in.speaker > 0.0) {
                art = mix(art, float3(1.0), speakerGlyph(m / in.markR, speakerGlyphs, s, u.halo.z) * in.speaker);
            }
            float4 mark = float4(art * aMark, aMark);
            color = mark + color * (1.0 - mark.a);
        }
        return color * in.alpha;
    }

    // THE HALO (#2769, #2792): one pass, travelling or at rest, drawn over
    // every other face and under the faces it lifts — the one wearing it,
    // or the one the drop heads for (#2814). Travelling (the owner's ask, 2026-12-07), the heard face's halo
    // goes to the next one as a drop of light; at rest it is the same pass
    // with the drop landed on its face, round the face's arrival shape
    // (`MapHaloShape`: circle, rounded square, either less its badge's cut),
    // at the face's pulse. It starts where the face visibly ends. Its motion is the CPU's
    // (`MapHaloHandoff`, a spring): the shader draws one moment of it.
    // `MapHaloHandoffUniforms` is its Swift twin. Points, y down.
    struct HandoffUniforms {
        float4 bounds; float4 head; float4 tail; float4 from; float4 to; float4 view; float4 cuts; float4 outlines;
        float4 aspects; float4 wave;
    };

    // The mark's cut of the faces it leaves and joins (#2792): their tips,
    // found once for the quad — `fromTip`/`toTip` xy the tip's centre, z its
    // radius, w the rim's inset (radii); `fromDirs`/`toDirs` its toOutline
    // and toCut, as `faceVertex` hands them to `markCut`.
    struct HOut {
        float4 position [[position]]; float2 pt;
        float4 fromTip [[flat]]; float4 fromDirs [[flat]]; float4 toTip [[flat]]; float4 toDirs [[flat]];
    };

    // The glow at distance `d` (points) off a shape: full inside it (the
    // faces cover that), its glow outside, at `level`.
    static float handoffGlow(float d, float level) {
        float l = clamp(level, 0.0, 1.0);
        float reach = mix(kHaloReach.x, kHaloReach.y, l);
        float fade = 1.0 - smoothstep(0.0, reach, max(d, 0.0));
        return mix(kHaloOpacity.x, kHaloOpacity.y, l) * fade * fade;
    }

    // A face's outline at `c`, of radius `r` (points), corner (its radii)
    // and aspect (#2785: its rectangle at its square's area), as a signed
    // distance in points. A radius under half a point is a circle shrunk
    // past nothing: its glow fades out rather than leaving a dot.
    static float handoffShape(float2 p, float2 c, float r, float corner, float aspect) {
        if (r <= 0.5) { return length(p - c) - r; }
        return outlineBox((p - c) / r, corner, faceHalf(aspect)) * r;
    }

    // A badged face's tip (#2792), measured as `faceVertex` measures it:
    // outline `outlineR` (points), at `ppp` pixels per point, its round
    // badge `markD` radii wide (#3046).
    static void handoffTip(float outlineR, float corner, float aspect, float rim, float ppp, float markD,
                           thread float4 &tip, thread float4 &dirs) {
        float rr = max(outlineR, 0.01);
        float r = max(kRoundTip * markD, min(kMarkMinTipPx / (rr * ppp), 0.5 * markD));
        float inset = rim / rr;
        float2 box = faceHalf(aspect);
        float2 c; float2 o; float2 k;
        markTip(faceExponent(corner), r, inset, box, box.y + kRoundOutward * markD, 0.5 * markD, kRoundGap * markD,
                c, o, k);
        tip = float4(c, r, inset);
        dirs = float4(o, k);
    }

    // A badged face's visible shape when it cuts (#2792): its picture LESS
    // the mark's cut, the distance its own halo is measured from
    // (`faceFragment`'s `dHalo`) — drawn at its outline `outlineR` (the
    // picture a rim `rim` inside it) and offset by how far the drop's shape
    // `r` still is from that picture's edge, so it grows and sinks as the
    // plain shape does. Landed (`r` its visible radius: the picture's edge
    // when bare, a rim further out when its rim follows the cut) it IS the
    // face's halo: no cut snapping in.
    static float handoffCutShape(float2 p, float2 c, float outlineR, float rim, float r, float corner,
                                 float aspect, float markD, float4 tip, float4 dirs) {
        float rr = max(outlineR, 0.01);
        float2 l = (p - c) / rr;
        float2 box = faceHalf(aspect);
        float d = markCut(l, outlineBox(l, corner, box) + tip.w, tip.xy, dirs.xy, dirs.zw, tip.z,
                          box.y + kRoundOutward * markD, 0.5 * markD, kRoundGap * markD) * rr;
        return d + (outlineR - rim) - r;
    }

    // The smooth union of two distances (iq's polynomial smin): where the
    // drop and a face's shape melt into each other, like liquid.
    static float handoffUnion(float a, float b, float k) {
        if (k <= 0.0) { return min(a, b); }
        float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
        return mix(b, a, h) - k * h * (1.0 - h);
    }

    // The drop: a round head of radius `r1` and a tapering tail `h` long to a
    // tip of radius `r2`, along +y (iq's uneven capsule — the circles joined
    // by their common tangents, a teardrop).
    static float handoffDrop(float2 p, float r1, float r2, float h) {
        if (h <= r1 - r2 + 0.01) { return length(p) - r1; }
        p.x = abs(p.x);
        float b = (r1 - r2) / h;
        float a = sqrt(1.0 - b * b);
        float k = dot(p, float2(-b, a));
        if (k < 0.0) { return length(p) - r1; }
        if (k > a * h) { return length(p - float2(0.0, h)) - r2; }
        return dot(p, float2(a, b)) - r1;
    }

    // How much of the face the halo leaves covers `p`, 0…1 (#2951): its
    // picture's edge where the face visibly ends — less its mark's cut, plus
    // the mark, when it cuts — antialiased over a pixel.
    // Nothing with no face left (the halo at rest, `outlines.y` 0).
    static float leavingHole(float2 p, constant HandoffUniforms &h, float4 fromTip, float4 fromDirs) {
        if (h.outlines.y <= 0.5) { return 0.0; }
        float ppp = max(h.cuts.w, 1.0);
        if (h.cuts.x <= 0.0) { return coverage(handoffShape(p, h.from.xy, h.outlines.y, h.from.w, h.aspects.x) * ppp); }
        float rr = max(h.outlines.x, 0.01);
        float2 box = faceHalf(h.aspects.x);
        float2 m = (p - h.from.xy) / rr - float2(0.0, box.y + kRoundOutward * h.cuts.x);
        float picture = handoffCutShape(p, h.from.xy, h.outlines.x, h.cuts.z, h.outlines.y, h.from.w, h.aspects.x,
                                        h.cuts.x, fromTip, fromDirs);
        return coverage(min(picture, (length(m) - 0.5 * h.cuts.x) * rr) * ppp);
    }

    // THE RETICLE'S RING BECOMES THE HEARD FACE'S HALO (#3073, the owner
    // 2026-12-21): the ring at `wave.zw`, morphed in place into the halo's
    // shape `d` by `1 − wave.y` — its distance a blend of the two, its band
    // from the ring's width to the halo's reach, its colour from white to
    // the gradient, its strength from the ring's to the glow's. Drawn over
    // the faces while it morphs (`MapFacesDrawList.halosOver`), so the ring
    // is seen leaving the reticle and wrapping the face: inside the face
    // (`dTo`, its visible edge) the ring fades out as it becomes the halo and
    // the glow never shows — at 1 it IS the halo round its opaque face, which
    // the pass under the face takes over (`wave.y` 0: never called).
    // `MapReticleBlend` is its twin. The white ring keeps the reticle's soft
    // dark shadow a little lower, so it reads over a white face.
    static float4 reticleMorph(float2 p, float d, float dTo, float g, constant HandoffUniforms &h) {
        float e = 1.0 - clamp(h.wave.y, 0.0, 1.0);
        float ppp = max(h.cuts.w, 1.0);
        float shape = mix(length(p - h.wave.zw) - kReticleRing.x, d, e);
        float low = mix(length(p - h.wave.zw - float2(0.0, 0.75)) - kReticleRing.x, d, e);
        float width = mix(kReticleRing.y, kHaloReach.x, e);
        float aa = 0.5 / ppp;
        float keep = 1.0 - e * coverage(dTo * ppp);
        float ring = (1.0 - smoothstep(-aa, aa, abs(shape) - 0.5 * width)) * kReticleRing.z * keep;
        float shade = 0.35 * (1.0 - smoothstep(-0.5, 1.75, abs(low) - 0.5 * width)) * kReticleRing.z * keep;
        float4 white = float4(float3(ring), ring + shade * (1.0 - ring));
        float glow = handoffGlow(shape, h.view.w) * h.view.z * (1.0 - coverage(dTo * ppp));
        return mix(white, float4(mix(kHaloStart, kHaloEnd, g) * glow, glow), e);
    }

    // One point of the halo's pass (`handoffFragment`), its faces' tips found
    // (`handoffTips`): the tests run it on the GPU too.
    static float4 handoffColour(float2 p, constant HandoffUniforms &h, float4 fromTip, float4 fromDirs,
                                float4 toTip, float4 toDirs) {
        // The drop, in its own frame: y down its tail, x across it.
        float2 rel = p - h.head.xy;
        float2 back = h.tail.xy;
        float2 q = float2(dot(rel, float2(-back.y, back.x)), dot(rel, back));
        float d = handoffDrop(q, max(h.head.z, 0.5), min(h.tail.w, h.head.z), h.tail.z);
        // ⚠️ THE DROP'S HEAD BECOMES THE FACE IT CUTS INTO (#2792, the
        // owner on the device, 2026-12-08). Its head is a disc that lands on
        // the face's centre at the face's size: into a full shape it melts
        // like liquid, but a cut shape it could only fade into — "pas aussi
        // fluide, organique". The head now MORPHS into the cut shape as it
        // arrives (and out of the one it leaves): its distance goes from the
        // disc's to the cut shape's, drawn round the head at the head's size,
        // by how far that face's shape has risen; the tail stays the tail
        // outside it. Landed, the head IS the face's shape, cut and all.
        float r1 = max(h.head.z, 0.5);
        // On a wide face the head stretches along its long side into the
        // ellipse the face holds (#2952, `MapHaloShape.waveStretch`): the
        // wave it melts into the outline lower, spread along it.
        float stretch = max(h.wave.x, 1.0);
        float disc = stretch > 1.0001 ? markEllipse(rel, float2(r1 * stretch, r1)) : length(rel) - r1;
        float head = disc;
        if (h.cuts.x > 0.0) {
            float scale = h.outlines.x / max(h.outlines.y, 0.01);
            float cut = handoffCutShape(p, h.head.xy, r1 * scale, h.cuts.z, r1, h.from.w, h.aspects.x, h.cuts.x,
                                        fromTip, fromDirs);
            head = mix(head, cut, clamp(h.from.z / max(h.outlines.y, 0.01), 0.0, 1.0));
        }
        if (h.cuts.y > 0.0) {
            float scale = h.outlines.z / max(h.outlines.w, 0.01);
            float cut = handoffCutShape(p, h.head.xy, r1 * scale, h.cuts.z, r1, h.to.w, h.aspects.y, h.cuts.y,
                                        toTip, toDirs);
            head = mix(head, cut, clamp(h.to.z / max(h.outlines.w, 0.01), 0.0, 1.0));
        }
        // The tail outside the head's disc, and the head as it is now.
        d = min(head, max(d, -disc));
        // The faces' shapes it leaves and joins, melted into it — a cutting
        // face's less its mark's cut, from the first frame (#2792).
        // A top face at its media's shape (#2785): its rectangle.
        float dFrom = h.cuts.x > 0.0
            ? handoffCutShape(p, h.from.xy, h.outlines.x, h.cuts.z, h.from.z, h.from.w, h.aspects.x, h.cuts.x,
                              fromTip, fromDirs)
            : handoffShape(p, h.from.xy, h.from.z, h.from.w, h.aspects.x);
        float dTo = h.cuts.y > 0.0
            ? handoffCutShape(p, h.to.xy, h.outlines.z, h.cuts.z, h.to.z, h.to.w, h.aspects.y, h.cuts.y, toTip, toDirs)
            : handoffShape(p, h.to.xy, h.to.z, h.to.w, h.aspects.y);
        d = handoffUnion(handoffUnion(d, dFrom, h.head.w), dTo, h.head.w);
        float glow = handoffGlow(d, h.view.w);
        glow *= h.view.z; // dimmer midway, bright at either face
        // ⚠️ NEVER OVER THE FACE IT LEAVES (#2951, the owner's device
        // 2026-12-15: the leaving face turned into an opaque violet-to-cyan
        // square). The glow is full inside its shapes, and the face it leaves
        // lies UNDER this pass till the drop has cleared it (#2814): the
        // drop's fill covered its picture. Masked out inside that face —
        // its picture less its mark's cut, and its mark (#2792), at its
        // corner and shape (#2785, #2949) — the halo is a ring with the face
        // as its hole, and the drop a bead pulled off its edge toward the
        // target. The picture's edge is `MapHaloShape.edgeDistance`'s.
        glow *= 1.0 - leavingHole(p, h, fromTip, fromDirs);
        // The signature gradient across it, as round a face — on a face's
        // scale even while the head is a spark, so the tail keeps both ends —
        // along its axis, turning slowly round the face (#2831).
        float2 axis = length(h.aspects.zw) > 0.5 ? h.aspects.zw : float2(0.70710678, -0.70710678);
        float g = clamp(0.5 + dot(p - h.head.xy, axis) / max(h.head.z, 24.0) * 0.5, 0.0, 1.0);
        if (h.wave.y > 0.0) { return reticleMorph(p, d, dTo, g, h); }
        return float4(mix(kHaloStart, kHaloEnd, g) * glow, glow);
    }

    // The tips of the faces it leaves and joins, once for the quad.
    static void handoffTips(constant HandoffUniforms &h, thread float4 &fromTip, thread float4 &fromDirs,
                            thread float4 &toTip, thread float4 &toDirs) {
        fromTip = float4(0.0); fromDirs = float4(1.0, 0.0, -1.0, 0.0);
        toTip = fromTip; toDirs = fromDirs;
        if (h.cuts.x > 0.0) {
            handoffTip(h.outlines.x, h.from.w, h.aspects.x, h.cuts.z, h.cuts.w, h.cuts.x, fromTip, fromDirs);
        }
        if (h.cuts.y > 0.0) {
            handoffTip(h.outlines.z, h.to.w, h.aspects.y, h.cuts.z, h.cuts.w, h.cuts.y, toTip, toDirs);
        }
    }

    vertex HOut handoffVertex(uint vid [[vertex_id]], constant HandoffUniforms &h [[buffer(1)]]) {
        float2 corner = float2((vid & 1u) ? 1.0 : 0.0, (vid & 2u) ? 1.0 : 0.0);
        HOut o;
        o.pt = mix(h.bounds.xy, h.bounds.zw, corner);
        o.position = float4(o.pt.x / h.view.x * 2.0 - 1.0, 1.0 - o.pt.y / h.view.y * 2.0, 0.5, 1.0);
        handoffTips(h, o.fromTip, o.fromDirs, o.toTip, o.toDirs);
        return o;
    }

    fragment float4 handoffFragment(HOut in [[stage_in]], constant HandoffUniforms &h [[buffer(1)]]) {
        return handoffColour(in.pt, h, in.fromTip, in.fromDirs, in.toTip, in.toDirs);
    }
    """

    /// The whole library: the faces', the flowers' (#2863) and the places'
    /// names' (#3103).
    static var library: String { source + MapFlowerShaders.source + MapPlaceLabelShaders.source }

    static let vertexName = "faceVertex"
    static let fragmentName = "faceFragment"
    static let handoffVertexName = "handoffVertex"
    static let handoffFragmentName = "handoffFragment"
}

/// The faces' library and pipelines, compiled once per process and off the
/// main thread (`prewarm`), so the custom layer's first frame finds them
/// ready. A frame that comes first compiles in place, as the spike did.
final class MapFacesShaderCache: @unchecked Sendable {
    static let shared = MapFacesShaderCache()

    /// The pipeline's formats: Mapbox's colour and depth attachments.
    struct Key: Hashable {
        let color: MTLPixelFormat
        let depth: MTLPixelFormat
        let samples: Int
    }

    /// What a pipeline draws: the faces, or the halo's handoff (#2769).
    enum Program: Hashable {
        case faces
        case handoff
        /// The flowers' shadows and dots (#2863).
        case flower
        /// A place's name (#3103).
        case placeLabel

        var functions: (vertex: String, fragment: String) {
            switch self {
            case .faces: (MapFacesShaders.vertexName, MapFacesShaders.fragmentName)
            case .handoff: (MapFacesShaders.handoffVertexName, MapFacesShaders.handoffFragmentName)
            case .flower: (MapFlowerShaders.vertexName, MapFlowerShaders.fragmentName)
            case .placeLabel: (MapPlaceLabelShaders.vertexName, MapPlaceLabelShaders.fragmentName)
            }
        }
    }

    private let lock = NSLock()
    private var library: MTLLibrary?
    private var pipelines: [PipelineKey: MTLRenderPipelineState] = [:]

    private struct PipelineKey: Hashable {
        let key: Key
        let program: Program
    }
    private var isCompiling = false
    /// How long the compile took, in ms, and where (for the log).
    private(set) var compileMs: Double = 0

    /// Compiles the library and Mapbox's usual pipeline in the background.
    func prewarm() {
        lock.lock()
        let started = isCompiling || library != nil
        isCompiling = true
        lock.unlock()
        guard !started, let device = MTLCreateSystemDefaultDevice() else { return }
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let begin = CACurrentMediaTime()
            guard let compiled = try? device.makeLibrary(source: MapFacesShaders.library, options: nil) else { return }
            lock.lock()
            if library == nil { library = compiled }
            compileMs = (CACurrentMediaTime() - begin) * 1000
            lock.unlock()
            let usual = Key(color: .bgra8Unorm, depth: .depth32Float_stencil8, samples: 1)
            _ = pipeline(device: device, key: usual)
            // The flowers' too: made on their first frame, a pipeline held
            // that frame long enough to be seen.
            _ = pipeline(device: device, key: usual, program: .flower)
        }
    }

    /// The library for `device`, compiled now if the prewarm has not landed.
    func library(device: MTLDevice) -> MTLLibrary? {
        lock.lock()
        if let library, library.device === device {
            lock.unlock()
            return library
        }
        lock.unlock()
        let begin = CACurrentMediaTime()
        guard let compiled = try? device.makeLibrary(source: MapFacesShaders.library, options: nil) else {
            print("[faces] shader compile failed")
            return nil
        }
        lock.lock()
        library = compiled
        compileMs = (CACurrentMediaTime() - begin) * 1000
        lock.unlock()
        return compiled
    }

    /// The pipeline for `key` drawing `program`, made once.
    func pipeline(device: MTLDevice, key: Key, program: Program = .faces) -> MTLRenderPipelineState? {
        let cacheKey = PipelineKey(key: key, program: program)
        lock.lock()
        if let cached = pipelines[cacheKey], cached.device === device {
            lock.unlock()
            return cached
        }
        lock.unlock()
        guard let library = library(device: device),
              let vertex = library.makeFunction(name: program.functions.vertex),
              let fragment = library.makeFunction(name: program.functions.fragment) else { return nil }
        let descriptor = Self.descriptor(key: key, vertex: vertex, fragment: fragment)
        do {
            let state = try device.makeRenderPipelineState(descriptor: descriptor)
            lock.lock()
            pipelines[cacheKey] = state
            lock.unlock()
            return state
        } catch {
            print("[faces] pipeline not made: \(error)")
            return nil
        }
    }

    /// Premultiplied alpha over Mapbox's frame, its depth and stencil
    /// attachments declared and never written.
    private static func descriptor(
        key: Key, vertex: MTLFunction, fragment: MTLFunction
    ) -> MTLRenderPipelineDescriptor {
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.label = "map-faces"
        descriptor.vertexFunction = vertex
        descriptor.fragmentFunction = fragment
        descriptor.rasterSampleCount = key.samples
        if let color = descriptor.colorAttachments[0] {
            color.pixelFormat = key.color
            color.isBlendingEnabled = true
            color.rgbBlendOperation = .add
            color.alphaBlendOperation = .add
            color.sourceRGBBlendFactor = .one
            color.sourceAlphaBlendFactor = .one
            color.destinationRGBBlendFactor = .oneMinusSourceAlpha
            color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        }
        switch key.depth {
        case .depth32Float_stencil8:
            descriptor.depthAttachmentPixelFormat = key.depth
            descriptor.stencilAttachmentPixelFormat = key.depth
        case .depth32Float, .depth16Unorm:
            descriptor.depthAttachmentPixelFormat = key.depth
        case .stencil8:
            descriptor.stencilAttachmentPixelFormat = key.depth
        default:
            break
        }
        return descriptor
    }
}
