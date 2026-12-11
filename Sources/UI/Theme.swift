// Mochy iOS — unofficial iOS port of Mochy Music (github.com/realidkroo/mochy-music), GPL-3.0.

import CoreImage
import SwiftUI
import UIKit

enum Theme {
    static let accent = Color("AccentColor")
    static let background = Color(red: 0.04, green: 0.04, blue: 0.05)
    static let card = Color.white.opacity(0.06)
    static let secondaryText = Color.white.opacity(0.6)
    static let corner: CGFloat = 14
}

/// Small in-memory image cache so artwork doesn't flicker while scrolling.
final class ImageCache {
    static let shared = ImageCache()
    private let cache = NSCache<NSURL, UIImage>()

    init() {
        cache.countLimit = 400
    }

    func image(for url: URL) -> UIImage? { cache.object(forKey: url as NSURL) }
    func store(_ image: UIImage, for url: URL) { cache.setObject(image, forKey: url as NSURL) }

    func load(_ url: URL) async -> UIImage? {
        if let cached = image(for: url) { return cached }
        guard let (data, _) = try? await URLSession.shared.data(from: url), let image = UIImage(data: data) else { return nil }
        store(image, for: url)
        return image
    }
}

struct ArtworkImage: View {
    let url: String?
    var size: Int = 544
    var cornerRadius: CGFloat = 10
    var circle = false

    @State private var image: UIImage?

    private var resolved: URL? { upscaledThumbnail(url, size: size) }

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Rectangle()
                    .fill(LinearGradient(
                        colors: [Color.white.opacity(0.10), Color.white.opacity(0.04)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ))
                    .overlay(Image(systemName: "music.note").foregroundStyle(.white.opacity(0.3)))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: circle ? 1000 : cornerRadius, style: .continuous))
        .task(id: resolved) {
            guard let resolved else {
                image = nil
                return
            }
            if let cached = ImageCache.shared.image(for: resolved) {
                image = cached
                return
            }
            image = await ImageCache.shared.load(resolved)
        }
    }
}

/// Average color of the artwork, used to tint the player like Mochy's dynamic theme.
enum ArtworkColor {
    private static let context = CIContext(options: [.workingColorSpace: NSNull()])

    static func dominant(of image: UIImage) -> Color? {
        guard let input = CIImage(image: image) else { return nil }
        let extent = CIVector(x: input.extent.origin.x, y: input.extent.origin.y, z: input.extent.size.width, w: input.extent.size.height)
        guard let filter = CIFilter(name: "CIAreaAverage", parameters: [kCIInputImageKey: input, kCIInputExtentKey: extent]),
              let output = filter.outputImage else { return nil }
        var bitmap = [UInt8](repeating: 0, count: 4)
        context.render(output, toBitmap: &bitmap, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: nil)
        var red = Double(bitmap[0]) / 255
        var green = Double(bitmap[1]) / 255
        var blue = Double(bitmap[2]) / 255
        // Keep it dark enough for white text.
        let brightness = 0.299 * red + 0.587 * green + 0.114 * blue
        if brightness > 0.45 {
            let factor = 0.45 / brightness
            red *= factor
            green *= factor
            blue *= factor
        }
        return Color(red: red, green: green, blue: blue)
    }

    static func load(_ thumbnail: String?) async -> Color? {
        guard let url = upscaledThumbnail(thumbnail, size: 120), let image = await ImageCache.shared.load(url) else { return nil }
        return dominant(of: image)
    }
}

struct LoadingView: View {
    var body: some View {
        ProgressView()
            .tint(.white)
            .frame(maxWidth: .infinity, minHeight: 200)
    }
}

struct ErrorStateView: View {
    let message: String
    var retry: (() -> Void)?

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 36))
                .foregroundStyle(Theme.secondaryText)
            Text(message)
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.secondaryText)
            if let retry {
                Button("Reintentar", action: retry)
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, minHeight: 240)
    }
}

struct EmptyStateView: View {
    let icon: String
    let title: String
    var message: String?

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 40))
                .foregroundStyle(Theme.accent.opacity(0.8))
            Text(title).font(.headline)
            if let message {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity)
    }
}

extension View {
    func cardBackground() -> some View {
        background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
    }
}
