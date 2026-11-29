import AppKit
import MarkdownUI
import SwiftMath
import SwiftUI

extension MathFont {
    var displayName: String {
        switch self {
        case .latinModernFont: return "Latin Modern Math"
        case .kpMathLightFont: return "KpMath Light"
        case .kpMathSansFont: return "KpMath Sans"
        case .xitsFont: return "XITS Math"
        case .termesFont: return "TeX Gyre Termes Math"
        case .asanaFont: return "Asana Math"
        case .eulerFont: return "Euler Math"
        case .firaFont: return "Fira Math"
        case .notoSansFont: return "Noto Sans Math"
        case .libertinusFont: return "Libertinus Math"
        case .garamondFont: return "Garamond Math"
        case .leteSansFont: return "Lete Sans Math"
        @unknown default: return rawValue
        }
    }
}

/// Serializes font initialization and typesetting, with a bounded raster cache.
actor MathRenderer {
    static let shared = MathRenderer()
    private let cache = NSCache<NSString, NSImage>()

    init() {
        cache.countLimit = 256
        cache.totalCostLimit = 32 * 1024 * 1024
    }

    func image(latex: String, display: Bool, fontSize: CGFloat, font: MathFont = .latinModernFont) -> NSImage {
        let key = "\(font.rawValue):\(display):\(fontSize):\(latex)" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        var math = MathImage(latex: latex, fontSize: fontSize, textColor: .black,
                             labelMode: display ? .display : .text)
        math.font = font
        let (_, rendered, layout) = math.asImage()
        let fallback = latex as NSString
        let fallbackFont = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        let attributes: [NSAttributedString.Key: Any] = [.font: fallbackFont, .foregroundColor: NSColor.black]
        let size = rendered?.size ?? fallback.size(withAttributes: attributes)
        // Force drawing on this actor, so SwiftUI never typesets or decodes on the main thread.
        let width = max(1, Int(ceil(size.width * 2)))
        let height = max(1, Int(ceil(size.height * 2)))
        guard width <= 16384, height <= 16384, width * height <= 16_000_000,
              let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return NSImage(size: .zero) }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x: 2, y: 2)
        if let rendered {
            rendered.draw(in: CGRect(origin: .zero, size: size))
        } else {
            fallback.draw(at: .zero, withAttributes: attributes)
        }
        NSGraphicsContext.restoreGraphicsState()
        bitmap.size = size
        let image = NSImage(size: size)
        image.addRepresentation(bitmap)
        image.isTemplate = true
        if !display {
            // MathImage vertically centers the typeset line in the rounded bitmap.
            let baseline = layout.map {
                $0.descent + (size.height - max($0.ascent + $0.descent, fontSize / 2)) / 2
            } ?? -fallbackFont.descender
            image.alignmentRect = CGRect(x: 0, y: baseline, width: size.width, height: size.height - baseline)
            image.accessibilityDescription = latex
        }
        cache.setObject(image, forKey: key, cost: width * height * 4)
        return image
    }
}

struct MathInlineImageProvider: InlineImageProvider, Equatable {
    let fontSize: CGFloat
    let font: MathFont

    func image(with url: URL, label: String) async throws -> Image {
        guard let math = MathMarkdown.decode(url) else {
            return try await DefaultInlineImageProvider.default.image(with: url, label: label)
        }
        let image = await MathRenderer.shared.image(
            latex: math.latex, display: math.display, fontSize: fontSize, font: font
        )
        return Image(nsImage: image).renderingMode(.template)
    }

    func inlineText(latex: String) async -> Text {
        let image = await MathRenderer.shared.image(latex: latex, display: false, fontSize: fontSize, font: font)
        return Text(Image(nsImage: image).renderingMode(.template))
            .baselineOffset(-image.alignmentRect.minY)
    }
}

struct MathImageView: View {
    let url: URL
    let fontSize: CGFloat
    let font: MathFont
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                GeometryReader { geometry in
                    ScrollView(.horizontal) {
                        Image(nsImage: image).renderingMode(.template)
                            .accessibilityLabel(MathMarkdown.decode(url)?.latex ?? "Math")
                            .frame(minWidth: geometry.size.width)
                    }
                }
                .frame(height: image.size.height + 12)
            } else {
                Text(MathMarkdown.decode(url)?.latex ?? "")
                    .font(.system(size: fontSize, design: .serif))
            }
        }
        .frame(maxWidth: .infinity)
        .task(id: "\(url):\(fontSize):\(font.rawValue)") {
            guard let math = MathMarkdown.decode(url) else { return }
            let rendered = await MathRenderer.shared.image(
                latex: math.latex, display: math.display, fontSize: fontSize, font: font
            )
            guard !Task.isCancelled else { return }
            image = rendered
        }
    }
}
