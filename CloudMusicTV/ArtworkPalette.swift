import CoreGraphics
import SwiftUI
import UIKit

/// 封面主色提取结果：primary 用于流光主色晕，secondary 用于暗部辅色
/// 算法参考开源项目 Wow-CaiCai/Coda 的 ArtworkPalette（小位图 + 饱和度加权圆形均值）
struct ArtworkColors: Equatable {
    var primary: Color
    var secondary: Color

    static let fallback = ArtworkColors(
        primary: Color(red: 0.48, green: 0.13, blue: 0.22),
        secondary: Color(red: 0.12, green: 0.06, blue: 0.10)
    )
}

enum ArtworkPalette {
    private final class Box: NSObject {
        let colors: ArtworkColors
        init(_ colors: ArtworkColors) { self.colors = colors }
    }

    private static let cache: NSCache<NSString, Box> = {
        let c = NSCache<NSString, Box>()
        c.countLimit = 256
        return c
    }()

    static func extract(from image: UIImage, cacheKey: String) -> ArtworkColors {
        if let cached = cache.object(forKey: cacheKey as NSString) { return cached.colors }
        let colors = compute(from: image)
        cache.setObject(Box(colors: colors), forKey: cacheKey as NSString)
        return colors
    }

    private static func compute(from image: UIImage) -> ArtworkColors {
        guard let cgImage = image.cgImage else { return .fallback }
        let size = 10
        let bytesPerPixel = 4
        let bytesPerRow = bytesPerPixel * size
        var rawData = [UInt8](repeating: 0, count: size * size * bytesPerPixel)
        guard let context = CGContext(
            data: &rawData,
            width: size, height: size,
            bitsPerComponent: 8, bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        ) else { return .fallback }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))

        var samples: [(h: CGFloat, s: CGFloat, b: CGFloat, weight: CGFloat)] = []
        for y in 0..<size {
            for x in 0..<size {
                let offset = (y * size + x) * bytesPerPixel
                let r = CGFloat(rawData[offset]) / 255.0
                let g = CGFloat(rawData[offset + 1]) / 255.0
                let b = CGFloat(rawData[offset + 2]) / 255.0
                let a = CGFloat(rawData[offset + 3]) / 255.0
                guard a > 0.1 else { continue }

                let maxC = max(r, max(g, b))
                let minC = min(r, min(g, b))
                let delta = maxC - minC
                let s = maxC == 0 ? 0 : delta / maxC
                var h: CGFloat = 0
                if delta > 0.00001 {
                    if r == maxC { h = (g - b) / delta }
                    else if g == maxC { h = 2 + (b - r) / delta }
                    else { h = 4 + (r - g) / delta }
                    h /= 6
                    if h < 0 { h += 1 }
                }
                // 饱和度加权、偏好中等亮度，避免取到纯黑/纯白边框
                let weight = s * (1 - abs(maxC - 0.55))
                samples.append((h, s, maxC, max(weight, 0.01)))
            }
        }
        guard !samples.isEmpty else { return .fallback }

        var sinSum: CGFloat = 0, cosSum: CGFloat = 0, weightSum: CGFloat = 0
        var satSum: CGFloat = 0, brightSum: CGFloat = 0
        for sample in samples {
            let angle = sample.h * 2 * .pi
            sinSum += sin(angle) * sample.weight
            cosSum += cos(angle) * sample.weight
            satSum += sample.s * sample.weight
            brightSum += sample.b * sample.weight
            weightSum += sample.weight
        }
        var hue = atan2(sinSum, cosSum) / (2 * .pi)
        if hue < 0 { hue += 1 }
        let saturation = min(satSum / weightSum * 1.15, 0.72)
        let brightness = brightSum / weightSum

        let primary = Color(hue: hue, saturation: saturation,
                            brightness: min(max(brightness, 0.32), 0.5))
        let secondary = Color(hue: (hue + 0.06).truncatingRemainder(dividingBy: 1),
                              saturation: min(saturation * 1.1, 0.8),
                              brightness: min(max(brightness * 0.5, 0.12), 0.26))
        return ArtworkColors(primary: primary, secondary: secondary)
    }
}
