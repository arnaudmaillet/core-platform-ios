import CoreModels
import CoreNavigation
import CoreStorage
import MediaCore
import MediaCoreFixtures
import Testing
import Transitions
import UIKit
@testable import Feed
@testable import PostGrid
@testable import PostSurfaces

/// The picture area (#2748, the default since 2026-12-06): a media page's picture
/// runs from the screen's top to the page strip's line, the bottom bar on
/// black; the framing rule and the flights are measured against the area.
/// Off, the page is the whole screen, as before.
@MainActor
struct SnapMediaAreaTests {
    /// A screen size, its frozen safe-area bottom (the toolbar's 52 pt zone,
    /// `SnapToolbarZone.height`, over the home indicator's inset) and what
    /// the issue asks the PR to state: the area's height and how much of a
    /// 9:16 clip filling it is cropped, today (the whole screen) and with
    /// the area, on 3x pixels (the strip's line is checked against the chrome
    /// itself).
    struct Screen: Sendable, CustomTestStringConvertible {
        let name: String
        let size: CGSize
        let safeAreaBottom: CGFloat
        let areaHeight: CGFloat
        /// The share of a 9:16 clip's width lost today, on the whole screen.
        let todayWidthCrop: CGFloat
        /// The shares of its width and height lost in the area.
        let areaWidthCrop: CGFloat
        let areaHeightCrop: CGFloat
        var testDescription: String { name }
    }

    nonisolated static let screens: [Screen] = [
        // A screen shorter than 9:16 once the bar is taken away: the clip
        // still fills, cropped at the top and bottom instead of the sides.
        Screen(name: "iPhone SE", size: CGSize(width: 375, height: 667), safeAreaBottom: 52,
               areaHeight: 613, todayWidthCrop: 0.0005, areaWidthCrop: 0, areaHeightCrop: 0.0805),
        Screen(name: "iPhone 16e", size: CGSize(width: 390, height: 844), safeAreaBottom: 86,
               areaHeight: 756, todayWidthCrop: 0.1785, areaWidthCrop: 0.0829, areaHeightCrop: 0),
        Screen(name: "iPhone 18 Pro", size: CGSize(width: 402, height: 874), safeAreaBottom: 86,
               areaHeight: 786, todayWidthCrop: 0.1823, areaWidthCrop: 0.0908, areaHeightCrop: 0),
        Screen(name: "iPhone 17 Pro Max", size: CGSize(width: 440, height: 956), safeAreaBottom: 86,
               areaHeight: 868, todayWidthCrop: 0.1818, areaWidthCrop: 0.0988, areaHeightCrop: 0),
    ]

    private static let clip = CGSize(width: 9, height: 16)

    // MARK: - The area

    /// From the screen's top to the strip's BOTTOM edge and the 1 pt the
    /// picture runs under it, beneath the band.
    @Test(arguments: screens)
    func theAreaRunsFromTheTopToTheStripsLine(_ screen: Screen) {
        let area = SnapMediaArea.rect(in: screen.size, safeAreaBottom: screen.safeAreaBottom, scale: 3)
        #expect(area == CGRect(x: 0, y: 0, width: screen.size.width, height: screen.areaHeight))
        let unit = SnapMediaArea.unitRect(in: screen.size, safeAreaBottom: screen.safeAreaBottom, scale: 3)
        #expect(unit.map { abs($0.height - screen.areaHeight / screen.size.height) < 0.000_1 } == true)
    }

    /// The strip draws ENTIRELY on the picture (the owner's device): the
    /// area runs past the strip's bottom as the chrome lays it out — midway
    /// between the caption and the comment field (#3060) — and the solid band starts at the
    /// strip's drawn bottom, over the overlap — so no row of the track is on
    /// the black, and the black starts under it. On every screen, the SE's
    /// (no home indicator under the toolbar's zone) included.
    @Test(arguments: screens)
    func theStripDrawsEntirelyOnThePictureAndTheBlackStartsUnderIt(_ screen: Screen) throws {
        let frame = CGRect(origin: .zero, size: screen.size)
        let feed = feed([Self.model("m", media: true, aspect: 9.0 / 16.0)], flag: true)
        let chrome = SnapChromeView(frame: frame)
        chrome.setFixedInsets(UIEdgeInsets(top: 103, left: 0, bottom: screen.safeAreaBottom, right: 0))
        chrome.configure(with: Self.model("m", media: true, aspect: 9.0 / 16.0))
        feed.applyColumnLayout(to: chrome, for: Self.model("m", media: true, aspect: 9.0 / 16.0))
        chrome.layoutIfNeeded()
        let scale = try #require(feed.pictureAreaScale)
        #expect(scale == chrome.traitCollection.displayScale)
        let strip = chrome.mediaPageBar.frame
        let area = SnapMediaArea.rect(in: frame.size, safeAreaBottom: screen.safeAreaBottom, scale: scale)
        let inset = SnapMediaArea.stripBottomInset(safeAreaBottom: screen.safeAreaBottom, scale: scale)
        #expect(abs((frame.height - strip.maxY) - inset) < 0.001,
                "the arithmetic's strip bottom is not the chrome's: \(strip)")
        #expect(area.maxY >= strip.maxY + 0.999, "the picture stops above the strip's bottom: \(area.maxY), \(strip)")
        let band = try #require(chrome.subviews.compactMap { $0 as? SnapBarGround.GroundView }.first)
        #expect(abs(band.frame.minY - strip.maxY) < 0.001, "the black does not start under the strip: \(band.frame)")
        #expect(band.frame.minY < area.maxY, "the overlap is not under the band")
    }

    /// The crop the issue states, per device: about 18 % of a 9:16 clip's
    /// width today, about 9–10 % in the area; on the SE, a sliver at the top
    /// and bottom instead of the sides.
    @Test(arguments: screens)
    func aNineBySixteenClipLosesAboutHalfAsMuch(_ screen: Screen) {
        let today = SnapMediaArea.cropShare(aspect: Self.clip, in: CGRect(origin: .zero, size: screen.size))
        let area = SnapMediaArea.rect(in: screen.size, safeAreaBottom: screen.safeAreaBottom, scale: 3)
        let flagged = SnapMediaArea.cropShare(aspect: Self.clip, in: area)
        #expect(abs(today.width - screen.todayWidthCrop) < 0.000_1, "today \(today)")
        #expect(abs(flagged.width - screen.areaWidthCrop) < 0.000_1, "area \(flagged)")
        #expect(abs(flagged.height - screen.areaHeightCrop) < 0.000_1, "area \(flagged)")
    }

    // MARK: - The framing rule, measured against the area

    /// `SnapMediaAspect` unchanged, inside the area: 9:16 fills it, 3:4 fits
    /// on its blur centred in it, a landscape clip fits on black centred in
    /// it — never in the screen.
    @Test func everyKindIsFramedInTheArea() {
        let size = CGSize(width: 402, height: 874)
        let area = SnapMediaArea.rect(in: size, safeAreaBottom: 86, scale: 3)
        #expect(SnapMediaAspect.presentation(for: Self.clip) == .fill)
        let clip = SnapMediaArea.pictureRect(aspect: Self.clip, in: area)
        #expect(clip.contains(area) && abs(clip.height - area.height) < 0.001, "9:16 does not fill: \(clip)")

        let photo = CGSize(width: 3, height: 4)
        #expect(SnapMediaAspect.presentation(for: photo) == .fitBlurred)
        let fitted = SnapMediaArea.pictureRect(aspect: photo, in: area)
        #expect(abs(fitted.width - 402) < 0.001 && abs(fitted.height - 536) < 0.001)
        #expect(abs(fitted.midY - area.midY) < 0.001, "3:4 not centred in the area: \(fitted)")

        let landscape = CGSize(width: 16, height: 9)
        #expect(SnapMediaAspect.presentation(for: landscape) == .fitBlack)
        let wide = SnapMediaArea.pictureRect(aspect: landscape, in: area)
        #expect(abs(wide.width - 402) < 0.001 && abs(wide.midY - area.midY) < 0.001, "landscape: \(wide)")
    }

    // MARK: - The page's card

    /// Flag on, a media page's card stops at the area, under the strip's
    /// line the screen hands over; flag off, or a text page, it is the whole
    /// page as before.
    @Test func theCardStopsAtTheAreaOnlyOnAMediaPageWithTheFlag() {
        let insets = UIEdgeInsets(top: 103, left: 0, bottom: 86, right: 0)
        let frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        func card(media: Bool, flag: Bool) -> CGRect {
            let cell = SnapFeedCell(frame: frame)
            cell.applyChromeInsets(insets, pictureAreaScale: flag ? 3 : nil)
            cell.configure(with: Self.model("m", media: media, aspect: 9.0 / 16.0),
                           pipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()), videoPlayback: nil)
            cell.layoutIfNeeded()
            return cell.mediaCard.frame
        }
        #expect(card(media: true, flag: true) == CGRect(x: 0, y: 0, width: 402, height: 786))
        #expect(card(media: true, flag: false) == frame)
        #expect(card(media: false, flag: true) == frame)
    }

    /// The pin moves by its own change: a spread the comments sheet added to
    /// the same constant survives a new inset, and the whole page comes back
    /// when the flag goes.
    @Test func theAreasPinMovesByItsOwnChange() throws {
        let stage = UIView(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let card = UIView()
        let pin = SnapMediaAreaPin()
        pin.install(card, in: stage)
        let bottom = try #require(stage.constraints.first { $0.firstItem === card && $0.firstAttribute == .bottom })
        pin.scale = 3
        pin.apply(safeAreaBottom: 86, hasMedia: true)
        #expect(bottom.constant == -88 && pin.bottomInset == 88)
        bottom.constant += 30 // the sheet's spread
        pin.apply(safeAreaBottom: 34, hasMedia: true)
        #expect(bottom.constant == -36 + 30 && pin.bottomInset == 36)
        pin.scale = nil
        pin.apply(safeAreaBottom: 34, hasMedia: true)
        #expect(bottom.constant == 30 && pin.bottomInset == 0)
    }

    // MARK: - The bar's ground

    /// Flag on, the band under the bar is opaque black at every row; off, it
    /// still composes with the scrim to its `target`.
    @Test func theBandUnderTheBarIsSolidBlackWithTheFlag() throws {
        let feed = feed([Self.model("m", media: true, aspect: 9.0 / 16.0)], flag: true)
        let chrome = SnapChromeView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        chrome.setFixedInsets(UIEdgeInsets(top: 103, left: 0, bottom: 86, right: 0))
        chrome.configure(with: Self.model("m", media: true, aspect: 9.0 / 16.0))
        feed.applyColumnLayout(to: chrome, for: Self.model("m", media: true, aspect: 9.0 / 16.0))
        chrome.layoutIfNeeded()
        let band = try #require(chrome.subviews.compactMap { $0 as? SnapBarGround.GroundView }.first)
        band.layoutIfNeeded()
        #expect(!band.isHidden && band.solid)
        #expect(!band.stopAlphas.isEmpty && band.stopAlphas.allSatisfy { $0 == 1 }, "\(band.stopAlphas)")
        feed.mediaAboveBar = false
        feed.applyColumnLayout(to: chrome, for: Self.model("m", media: true, aspect: 9.0 / 16.0))
        band.layoutIfNeeded()
        #expect(!band.solid && band.stopAlphas.contains { $0 < 1 })
    }

    /// ⚠️ THE BAR STANDS ON THE PICTURE'S MIRROR (#3012): given a picture, the
    /// band under the bar is a veil over it, and the mirror is the picture
    /// area flipped about the strip's bottom — the row under the line is the
    /// picture's last. Above the line the same picture, upright, fades in over
    /// `rampHeight` (the owner's device check: progressive, like Instagram's).
    /// ONE GRADIENT through the line (the owner's next check: ours stopped at
    /// the line, Instagram's runs on): over a white clip the page darkens row
    /// by row from above the line to the screen's bottom, never lighter, with
    /// no step at the line. Reduce Transparency puts the solid black back,
    /// with no ramp.
    @Test func theBarStandsOnTheBlurredMirrorOfThePicture() throws {
        let feed = feed([Self.model("m", media: true, aspect: 9.0 / 16.0)], flag: true)
        let frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        let chrome = SnapChromeView(frame: frame)
        chrome.setFixedInsets(UIEdgeInsets(top: 103, left: 0, bottom: 86, right: 0))
        chrome.configure(with: Self.model("m", media: true, aspect: 9.0 / 16.0))
        feed.applyColumnLayout(to: chrome, for: Self.model("m", media: true, aspect: 9.0 / 16.0))
        let picture = SnapBarGround.mirrorPicture(in: chrome)
        picture.image = UIGraphicsImageRenderer(size: CGSize(width: 9, height: 16)).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 9, height: 16))
        }
        chrome.layoutIfNeeded()
        let band = try #require(chrome.subviews.compactMap { $0 as? SnapBarGround.GroundView }.first)
        band.layoutIfNeeded()
        #expect(band.showsMirror && !band.mirror.isHidden)
        // Under the line, Instagram's veil (#3012, validated on device): the
        // gradient above the line stands in for the scrim.
        #expect(abs((band.stopAlphas.first ?? -1) - SnapInstagramScrim.veilAlpha(under: 0)) < 0.001)
        #expect(band.instagramScrim?.isHidden == false && chrome.scrimClip.isHidden,
                "the page's own scrim still draws over a picture that stops at the line")
        let strip = chrome.mediaPageBar.frame
        // A white clip, row by row from 40 pt above the line to the bottom.
        let white = Self.whiteClipProfile(chrome: chrome, band: band, from: strip.maxY - 40)
        let rises = zip(white, white.dropFirst()).filter { $1.light > $0.light + 0.0005 }
        #expect(rises.isEmpty, "the page gets lighter going down: \(rises.prefix(4))")
        let above = try #require(white.last { $0.y < strip.maxY })
        let under = try #require(white.first { $0.y >= strip.maxY })
        #expect(above.light - under.light < 0.01, "a step at the line: \(above) over \(under)")
        // And on down as Instagram's: the line's light, less its falloff a point.
        let bottom = try #require(white.last)
        let falloff = 1 - SnapInstagramScrim.falloff * (bottom.y - under.y)
        #expect(abs(bottom.light - under.light * falloff) < 0.01,
                "the bar does not darken on as Instagram's: \(under) → \(bottom)")
        let reflected = picture.convert(picture.bounds, to: chrome)
        #expect(abs(reflected.minY - strip.maxY) < 0.5, "the mirror does not start at the strip: \(reflected)")
        #expect(abs(reflected.height - strip.maxY) < 0.5, "the mirror is not the picture area's height: \(reflected)")
        #expect(picture.transform.d == -1, "the mirror is not upside down")

        // The ramp: the same picture, upright over the picture area, seen from
        // `rampHeight` above the strip to its bottom, under the scrim.
        let ramp = band.ramp
        #expect(!ramp.isHidden && ramp.picture.image === picture.image, "the ramp does not show the mirror's frame")
        let rampFrame = ramp.convert(ramp.bounds, to: chrome)
        #expect(abs(rampFrame.maxY - strip.maxY) < 0.5 && abs(rampFrame.minY - (strip.minY - SnapBarGround.rampHeight)) < 0.5,
                "the ramp does not end on the strip: \(rampFrame), strip \(strip)")
        let upright = ramp.picture.convert(ramp.picture.bounds, to: chrome)
        #expect(abs(upright.minY) < 0.5 && abs(upright.height - strip.maxY) < 0.5,
                "the ramp's picture is not the picture area: \(upright)")
        let rampIndex = try #require(chrome.subviews.firstIndex(of: ramp))
        let scrimIndex = try #require(chrome.subviews.firstIndex(of: chrome.scrimClip))
        #expect(rampIndex < scrimIndex, "the ramp is drawn over the scrim")
        let stops = SnapBarGround.RampView.fadeStops
        #expect(stops.first?.location == 0 && stops.first?.opacity == 0, "the ramp's top is not the sharp picture")
        #expect(stops.last?.location == 1 && stops.last?.opacity == 1, "the ramp is not whole at the line")
        #expect(zip(stops, stops.dropFirst()).allSatisfy { $0.location <= $1.location && $0.opacity <= $1.opacity })

        SnapBarGround.reducesTransparency = { true }
        band.setNeedsLayout()
        band.layoutIfNeeded()
        let reduced = (band.mirror.isHidden, band.stopAlphas, ramp.isHidden)
        SnapBarGround.reducesTransparency = { UIAccessibility.isReduceTransparencyEnabled }
        #expect(reduced.0, "the mirror showed under Reduce Transparency")
        #expect(reduced.2, "the ramp showed under Reduce Transparency")
        #expect(reduced.1.allSatisfy { $0 == 1 }, "not black under Reduce Transparency: \(reduced.1)")
    }

    /// The media page's bottom gradient (#3012): Instagram's measured one, from
    /// the line: one curve, never lighter going down, no step at the line, its
    /// fall under the line Instagram's — and the ramp's band, darker than the
    /// picture, fitted under it row by row, so the slope above the line is the
    /// curve's own and not the band's darkening.
    @Test func instagramsGradientRunsThroughTheLineWithTheBandFittedUnderIt() {
        typealias Curve = SnapInstagramScrim
        #expect(Curve.bandDarkening == MediaBackdrop.darkening)
        let rows = Array(stride(from: CGFloat(200), through: -100, by: -0.5))
        let lights = rows.map { Curve.light(above: $0) }
        #expect(zip(lights, lights.dropFirst()).allSatisfy { $1 <= $0 + 0.000_1 }, "lighter going down")
        #expect(abs(Curve.light(above: 0.25) - Curve.light(above: -0.25)) < 0.002, "a step at the line")
        #expect(Curve.light(above: Curve.height) == 1)
        let bottom = Curve.light(above: -88) / Curve.light(above: 0)
        #expect(abs(bottom - (1 - Curve.falloff * 88)) < 0.001)
        for above in stride(from: CGFloat(0), through: 40, by: 0.5) {
            let picture = 1 - Curve.bandDarkening * Curve.rampOpacity(above: above)
            let composite = (1 - Curve.overlayAlpha(above: above, ramp: true)) * picture
            #expect(abs(composite - Curve.light(above: above)) < 0.002,
                    "the band does not fit under the curve \(above) pt above the line: \(composite)")
        }
        for under in stride(from: CGFloat(0), through: 100, by: 1) {
            let mirror = (1 - Curve.bandDarkening) * (1 - Curve.veilAlpha(under: under))
            #expect(abs(mirror - Curve.light(above: -under)) < 0.002, "the veil is off \(under) pt under the line")
        }
    }

    // MARK: - The flight

    /// Flag on, every media page names its area to the flight — a filling
    /// page too, as a window whose picture covers the area; off, a filling
    /// page asks for nothing and a fitted one names no area, as before.
    @Test func theFlightLandsOnTheArea() throws {
        let tall = Self.model("m", media: true, aspect: 9.0 / 16.0)
        let off = feed([tall], flag: false)
        #expect(off.zoomPageFraming(sourcePicture: nil) == nil)

        let on = feed([tall], flag: true)
        let framing = try #require(on.zoomPageFraming(sourcePicture: nil))
        // The scale the screen's cells take.
        let scale = try #require(on.pictureAreaScale)
        #expect(scale == on.traitCollection.displayScale)
        let expected = try #require(SnapMediaArea.unitRect(
            in: on.view.bounds.size, safeAreaBottom: on.view.safeAreaInsets.bottom, scale: scale
        ))
        #expect(framing.fillsArea && framing.pictureArea == expected)
        let page = on.view.bounds.size
        // The window lands the picture on the page's area (the test host has
        // no window, so no safe area: the area is the strip's line alone).
        #expect(abs(framing.pageEndMediaRect(inWindowOfSize: page).height - expected.height * page.height) < 0.001)

        let photo = Self.model("p", media: true, aspect: 0.75)
        let fittedOff = try #require(feed([photo], flag: false).zoomPageFraming(sourcePicture: nil))
        #expect(fittedOff.pictureArea == nil && !fittedOff.fillsArea)
        let fittedOn = try #require(feed([photo], flag: true).zoomPageFraming(sourcePicture: nil))
        #expect(fittedOn.pictureArea == expected && !fittedOn.fillsArea)

        // A post not held yet (a cold open from the map, filmed by the owner):
        // the area all the same, never the page-sized hero.
        let cold = try #require(feed([], flag: true).zoomPageFraming(sourcePicture: nil))
        #expect(cold.fillsArea && cold.pictureArea == expected)
        #expect(feed([], flag: false).zoomPageFraming(sourcePicture: nil) == nil)

        // No shape anyone can vouch for: the page fills its area.
        let unknown = try #require(feed([Self.model("u", media: true, aspect: nil)], flag: true)
            .zoomPageFraming(sourcePicture: nil))
        #expect(unknown.fillsArea)
        let text = feed([Self.model("t", media: false, aspect: nil)], flag: true)
        #expect(text.zoomPageFraming(sourcePicture: nil) == nil)
    }

    /// The flight asks for its area with the tab bar still there, which takes
    /// 49 pt over the indicator; the page rests without it, over its own bar
    /// (#3281): one area, or the picture jumps at the landing. And again as the
    /// tab bar comes back, for the close.
    @Test(arguments: [CGFloat(34), 0])
    func theFlightLandsWhereThePageRestsWithoutTheTabBar(_ indicator: CGFloat) throws {
        let window = IndicatorWindow(frame: CGRect(x: 0, y: 0, width: 440, height: 956))
        window.indicator = indicator
        let stack = UIViewController()
        let feed = feed([Self.model("m", media: true, aspect: 9.0 / 16.0)], flag: true)
        stack.additionalSafeAreaInsets.bottom = indicator + 49
        stack.addChild(feed)
        stack.view.addSubview(feed.view)
        window.rootViewController = stack
        window.isHidden = false
        defer { window.isHidden = true }
        feed.view.frame = window.bounds
        window.layoutIfNeeded()
        #expect(feed.view.safeAreaInsets.bottom >= indicator + 49, "the premise: the tab bar's room")
        let takeOff = try #require(feed.zoomPageFraming(sourcePicture: nil)?.pictureArea)

        stack.additionalSafeAreaInsets.bottom = indicator
        window.layoutIfNeeded()
        let scale = try #require(feed.pictureAreaScale)
        let rest = SnapMediaArea.unitRect(
            in: feed.view.bounds.size, safeAreaBottom: feed.view.safeAreaInsets.bottom, scale: scale
        )
        #expect(takeOff == rest)

        stack.additionalSafeAreaInsets.bottom = indicator + 49
        window.layoutIfNeeded()
        #expect(feed.zoomPageFraming(sourcePicture: nil)?.pictureArea == rest, "the close")
    }

    private final class IndicatorWindow: UIWindow {
        var indicator: CGFloat = 34
        override var safeAreaInsets: UIEdgeInsets { UIEdgeInsets(top: 0, left: 0, bottom: indicator, right: 0) }
    }

    // MARK: - Helpers

    /// How much of a white clip's light the page shows on each row `from`
    /// `top` to the bottom, every point: over the line the picture under the
    /// scrim, blurring into the band (its darkening) through the ramp's fade;
    /// under it the band's mirror under the veil, whose stops the gradient
    /// joins with straight lines.
    private static func whiteClipProfile(
        chrome: SnapChromeView, band: SnapBarGround.GroundView, from top: CGFloat
    ) -> [(y: CGFloat, light: CGFloat)] {
        let line = chrome.mediaPageBar.frame.maxY
        let ramp = band.ramp.convert(band.ramp.bounds, to: chrome)
        let darkening = MediaBackdrop.darkening
        func interpolate(_ stops: [(at: CGFloat, value: CGFloat)], _ x: CGFloat) -> CGFloat {
            guard let first = stops.first, x > first.at else { return stops.first?.value ?? 0 }
            for (low, high) in zip(stops, stops.dropFirst()) where x <= high.at {
                return low.value + (high.value - low.value) * (x - low.at) / (high.at - low.at)
            }
            return stops.last?.value ?? 0
        }
        let fade = SnapBarGround.RampView.fadeStops.map { (at: $0.location, value: $0.opacity) }
        var points = Array(stride(from: CGFloat(0), to: band.bounds.height, by: SnapBarGround.stopSpacing))
        points.append(band.bounds.height)
        let veil = zip(points, band.stopAlphas).map { (at: $0, value: $1) }
        return stride(from: top, through: chrome.bounds.height, by: 1).map { y in
            guard y < band.frame.minY else {
                return (y, (1 - darkening) * (1 - interpolate(veil, y - band.frame.minY)))
            }
            let blur = y < ramp.minY ? 0 : interpolate(fade, (y - ramp.minY) / ramp.height)
            // The gradient above the line, which stands in for the scrim there.
            let overlay = SnapInstagramScrim.overlayAlpha(above: line - y, ramp: true)
            return (y, (1 - overlay) * (1 - darkening * blur))
        }
    }

    private func feed(_ models: [FeedItemDisplayModel], flag: Bool) -> SnapFeedViewController {
        let controller = SnapFeedViewController(
            viewModel: FeedViewModel(repository: AreaMuteFeedProvider(),
                                     unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents())),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            savedSounds: SavedSoundStore(scope: StorageScope()),
            viewer: { nil }
        )
        controller.mediaAboveBar = flag
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        controller.seedProjection(models)
        controller.view.layoutIfNeeded()
        controller.beginAppearanceTransition(true, animated: false)
        controller.endAppearanceTransition()
        return controller
    }

    private static func model(_ id: String, media: Bool, aspect: Double?) -> FeedItemDisplayModel {
        FeedItemDisplayModel(
            id: PostID(id), authorID: ProfileID("a"), authorName: "A", metaText: "",
            avatarURL: nil, caption: "caption",
            mediaURL: media ? URL(string: "https://example.test/\(id).jpg") : nil,
            mediaKind: .image, thumbnailURL: nil, audioText: nil,
            headAspectRatio: aspect
        )
    }
}

/// Vends nothing: these are about the page's geometry, not what it loads.
private final class AreaMuteFeedProvider: FeedProviding, @unchecked Sendable {
    func cachedFirstPage() async -> [FeedEntry]? { nil }
    func loadFirstPage() async throws -> FeedPage {
        FeedPage(entries: [], nextPageToken: nil, isCold: false)
    }
    func loadPage(afterToken token: String) async throws -> FeedPage {
        FeedPage(entries: [], nextPageToken: nil, isCold: false)
    }
    func loadPost(_ id: PostID) async throws -> FeedEntry {
        FeedEntry(
            post: Post(id: id, authorID: ProfileID("p"), caption: "", attachments: [],
                       publishedAt: Date(timeIntervalSince1970: 0)),
            author: AuthorSummary(id: ProfileID("p"), handle: "ava", displayName: "Ava", avatarURL: nil),
            likeCount: 0
        )
    }
}
