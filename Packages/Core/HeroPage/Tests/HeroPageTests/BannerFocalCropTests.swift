import CoreGraphics
import DesignSystem
import Testing
import UIKit
@testable import HeroPage

/// Where a banner cuts a picture taller than itself (the owner, 2026-10-15):
/// by its ratio — the centre for a square, a third of the way
/// down for a 9:16 portrait — or by its faces, always inside the picture.
struct BannerFocalCropTests {
    @Test func theFocusRisesWithThePicturesHeight() {
        #expect(BannerFocalCrop.focusY(aspect: 1.5) == 0.5)
        #expect(BannerFocalCrop.focusY(aspect: 1) == 0.5)
        #expect(abs(BannerFocalCrop.focusY(aspect: 9.0 / 16.0) - 1.0 / 3.0) < 0.001)
        #expect(abs(BannerFocalCrop.focusY(aspect: 0.3) - 1.0 / 3.0) < 0.001, "taller than 9:16 holds a third")
        let between = BannerFocalCrop.focusY(aspect: 0.75)
        #expect(between < 0.5 && between > 1.0 / 3.0)
    }

    @Test func theCutIsCentredOnTheFocusAndStaysInside() {
        let portrait = CGSize(width: 900, height: 1600)
        let cut = BannerFocalCrop.cropRect(imageSize: portrait, targetAspect: 1.3, focusY: 1.0 / 3.0)
        #expect(abs(cut.width / cut.height - 1.3) < 0.01)
        #expect(abs(cut.midY - 1600.0 / 3.0) < 1)
        let top = BannerFocalCrop.cropRect(imageSize: portrait, targetAspect: 1.3, focusY: 0.02)
        #expect(top.minY == 0, "a face at the very top cut outside the picture")
        let bottom = BannerFocalCrop.cropRect(imageSize: portrait, targetAspect: 1.3, focusY: 0.99)
        #expect(abs(bottom.maxY - 1600) < 0.5)
    }

    /// The focus lands where the caller asks for it in the cut (`anchor`) —
    /// the middle of what the banner SHOWS — not in the cut's own middle.
    @Test func theFocusLandsOnTheAnchor() {
        let portrait = CGSize(width: 900, height: 1600)
        let cut = BannerFocalCrop.cropRect(imageSize: portrait, targetAspect: 1, focusY: 0.5, anchor: 0.6)
        #expect(abs((800 - cut.minY) / cut.height - 0.6) < 0.01)
    }

    /// The banner's picture (#3210) is full width and runs under the avatar, but
    /// the page veils it: the subject is aimed at the middle of what is still
    /// more picture than page — not at the picture's middle, behind the name.
    /// On a short screen the fade starts at the top, so the aim goes up too.
    @MainActor @Test(arguments: [
        CGSize(width: 440, height: 956), CGSize(width: 402, height: 874), CGSize(width: 375, height: 667),
        CGSize(width: 320, height: 568),
    ])
    func thePictureAimsAtWhatStaysVisible(screen: CGSize) {
        let (aspect, anchor) = HeroBannerFormat.pictureCut(on: screen)
        let height = screen.width / aspect
        // From the screen's top: the parallax reserve is hidden above it.
        let subject = anchor * height - HeroBannerView.parallaxReserve
        let avatarTop = (screen.height * 0.35).rounded() - 6 - 48
        let foot = avatarTop + 96 + 44
        #expect(abs(height - HeroBannerView.parallaxReserve - foot) < 0.5, "a foot at \(height - 80)")
        let fade = PageFade.span(typeTop: avatarTop - 3, foot: foot)
        #expect(fade.opacity(at: subject) < 0.2, "\(fade.opacity(at: subject)) of the page over the subject")
        #expect(abs(fade.opacity(at: subject * 2) - 0.5) < 0.02, "not the middle of what is seen: \(subject)")
    }

    /// A picture as wide as the banner is not cut.
    @Test func aWidePictureIsNotCut() {
        let wide = CGSize(width: 1600, height: 900)
        #expect(BannerFocalCrop.cropRect(imageSize: wide, targetAspect: 1.3, focusY: 0.3) == CGRect(origin: .zero, size: wide))
        let image = UIGraphicsImageRenderer(size: wide).image { _ in }
        #expect(!BannerFocalCrop.needsCut(image))
    }

    @MainActor @Test func aPortraitImageIsCutToTheBanner() {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 90, height: 160), format: format).image { _ in }
        #expect(BannerFocalCrop.needsCut(image))
        let cut = BannerFocalCrop.cropped(image, focusY: 1.0 / 3.0)
        #expect(abs(cut.size.width / cut.size.height - BannerFocalCrop.defaultAspect) < 0.05)
    }
}
