import CoreModels
import DesignSystem
import HeroPage
import MediaCore
import Testing
import UIKit
@testable import Profile
@testable import ProfileData

/// The identity row, over a picture or without one: the name and the handle
/// beside the avatar's top half, the counters beside its bottom half.
@MainActor
struct ProfileIdentityRowTests {
    private struct SilentFetcher: ImageFetching {
        func fetchImageData(for url: URL) async throws -> Data { Data() }
    }

    private func header(width: CGFloat = 393, picture: Bool = true) -> ProfileHeaderView {
        let header = ProfileHeaderView(imagePipeline: ImagePipeline(fetcher: SilentFetcher()))
        header.chromeTopInset = 103
        header.configure(with: ProfileDisplayModel(profile: UserProfile(
            id: ProfileID("prof-1"),
            handle: "kenji.dev",
            displayName: "Kenji Tanaka",
            bio: "Building small tools for small teams.",
            avatarURL: picture ? URL(string: "https://kenji.example/avatar.jpg") : nil,
            websiteURL: URL(string: "https://kenji.example"),
            isVerified: false,
            followerCount: .exact(4),
            followingCount: .exact(4),
            reactionCount: .exact(1_000)
        )))
        header.frame = CGRect(x: 0, y: 0, width: width, height: 1)
        header.frame.size.height = header.systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        ).height
        header.setNeedsLayout()
        header.layoutIfNeeded()
        return header
    }

    /// Beside the avatar, two halves of its height: the name and the handle
    /// in the top one, the counters in the bottom one — under the name,
    /// leading-aligned with it.
    @Test(arguments: [true, false])
    func theIdentityRowSplitsTheAvatarsHeightInTwo(picture: Bool) {
        let header = header(picture: picture)
        #expect(header.bannerFormat == (picture ? .fade : .none))
        let avatar = header.debugAvatarFrame
        let names = header.debugNameHalfFrame
        let stats = header.debugStatsHalfFrame
        #expect(abs(avatar.height - 96) < 0.5)
        #expect(abs(names.minY - avatar.minY) < 0.5)
        #expect(abs(names.height - avatar.height / 2) < 0.5)
        #expect(abs(stats.minY - avatar.midY) < 0.5)
        #expect(abs(stats.maxY - avatar.maxY) < 0.5)
        #expect(names.minX > avatar.maxX)
        #expect(abs(stats.minX - names.minX) < 0.5)
        // The name and the handle sit INSIDE their half, the counters inside
        // theirs. (Over a picture the name rides its handle — as much air
        // under the handle as above it, the owner 2026-10-15 — and may rise
        // past its half's top.)
        if !picture { #expect(header.debugNameFrame.minY >= names.minY - 0.5) }
        #expect(header.debugHandleFrame.maxY <= names.maxY + 0.5)
        #expect(header.debugStatsFrame.minY >= stats.minY - 0.5)
        #expect(header.debugStatsFrame.maxY <= stats.maxY + 0.5)
        // Leading-aligned under the name: the first counter starts where the
        // name does.
        #expect(abs(header.debugStatsFrame.minX - header.debugNameFrame.minX) < 0.5)
        // And the bio follows the whole row, under the disc.
        #expect(header.debugTrayFrame.minY > avatar.maxY)
    }

    /// The picture lags the content on the way up, sliding under the fade.
    @Test func thePictureLagsThePage() {
        let header = header()
        header.setTravelled(100)
        #expect(abs(header.debugBannerPictureShift - 100 * HeroBannerView.parallaxShare) < 0.5)
    }

    /// The opaque grey IS the tone the platform's translucent gray button
    /// made on the page — measured, not assumed: a `.gray()` capsule drawn
    /// over the page, read back beside the title.
    @Test(arguments: [UIUserInterfaceStyle.light, .dark])
    func theOpaqueGreyIsTheGrayButtonOnThePage(style: UIUserInterfaceStyle) throws {
        let page = UIView(frame: CGRect(x: 0, y: 0, width: 200, height: 44))
        page.overrideUserInterfaceStyle = style
        page.backgroundColor = Surface.page
        var configuration = UIButton.Configuration.gray()
        configuration.cornerStyle = .capsule
        configuration.title = "x"
        let button = UIButton(configuration: configuration)
        button.frame = page.bounds
        page.addSubview(button)
        // In a (never shown) window of the style being measured: off one,
        // the button's background resolves in the light style whatever the
        // view's override says.
        let window = UIWindow(frame: page.bounds)
        window.overrideUserInterfaceStyle = style
        window.addSubview(page)
        button.updateConfiguration()
        window.layoutIfNeeded()
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(bounds: page.bounds, format: format).image { context in
            page.layer.render(in: context.cgContext)
        }
        page.removeFromSuperview()
        let cgImage = try #require(image.cgImage)
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = try #require(CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        // (40, 22): inside the capsule, clear of its rounding and of the title.
        context.draw(cgImage, in: CGRect(x: -40, y: -(CGFloat(cgImage.height) - 1 - 22), width: CGFloat(cgImage.width), height: CGFloat(cgImage.height)))
        var fill = (r: CGFloat(0), g: CGFloat(0), b: CGFloat(0), a: CGFloat(0))
        ProfileHeaderView.trayFill.resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
            .getRed(&fill.r, green: &fill.g, blue: &fill.b, alpha: &fill.a)
        let expected = [fill.r, fill.g, fill.b].map { Int(($0 * 255).rounded()) }
        let drawn = pixel.prefix(3).map(Int.init)
        for (a, b) in zip(expected, drawn) {
            #expect(abs(a - b) <= 3, "style \(style.rawValue): trayFill \(expected) vs .gray() on the page \(drawn)")
        }
    }
}
