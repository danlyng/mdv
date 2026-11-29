import AppKit
import SwiftUI
import MarkdownUI
import SwiftMath

/// Stable render inputs derived from the user's font and background choices.
/// Foreground and surface colors are calculated for contrast rather than chosen
/// independently from a preset palette.
struct ReaderStyle: Identifiable, Hashable {
    let id: String
    let isDark: Bool

    let background: Color
    let secondaryBackground: Color
    let text: Color
    let secondaryText: Color
    let tertiaryText: Color
    let heading: Color
    let link: Color
    let strong: Color
    let border: Color
    let divider: Color
    let blockquoteBar: Color

    // MARK: Typography

    var bodyFontFamily: FontProperties.Family = .system()
    var codeFontName: String? = nil
    var baseFontSize: CGFloat = 16
    var paragraphLineSpacingEm: CGFloat = 0.30
    var justifyParagraphs: Bool = false
    var articleHorizontalPadding: CGFloat = 40
    var articleMaxWidth: CGFloat? = 860

    // MARK: Heading scale

    var h1SizeEm: CGFloat = 1.75
    var h2SizeEm: CGFloat = 1.4
    var h3SizeEm: CGFloat = 1.15

    var headingFontWeight: Font.Weight = .semibold
    var strongFontWeight: Font.Weight = .semibold

    var showH1Rule: Bool = true
    var showH2Rule: Bool = false

    // MARK: Per-element spacing

    var paragraphBottomSpacing: CGFloat = 16
    var h1TopSpacing: CGFloat = 24
    var h1BottomSpacing: CGFloat = 16
    var h2TopSpacing: CGFloat = 24
    var h2BottomSpacing: CGFloat = 16
    var h3TopSpacing: CGFloat = 24
    var h3BottomSpacing: CGFloat = 16

    // MARK: Interactive accent

    var accent: Color = .accentColor

    // MARK: Code highlighting

    /// `nil` selects the light or dark syntax palette derived from the background.
    /// GitHub-Light / One-Dark default picked off `isDark` — see `resolvedCodePalette`.
    var codePalette: CodePalette? = nil

    var resolvedCodePalette: CodePalette {
        codePalette ?? (isDark ? .oneDarkDefault : .githubLightDefault)
    }
}

enum ReaderFontPreset: String, CaseIterable, Identifiable {
    case system
    case serif
    case rounded
    case monospaced
    case atkinson
    case alegreya
    case besley
    case openDyslexic

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return "System"
        case .serif: return "System Serif"
        case .rounded: return "System Rounded"
        case .monospaced: return "System Monospaced"
        case .atkinson: return "Atkinson Hyperlegible"
        case .alegreya: return "Alegreya"
        case .besley: return "Besley"
        case .openDyslexic: return "OpenDyslexic"
        }
    }

    var markdownFamily: FontProperties.Family {
        switch self {
        case .system: return .system()
        case .serif: return .system(.serif)
        case .rounded: return .system(.rounded)
        case .monospaced: return .system(.monospaced)
        case .atkinson: return .custom(FontRegistration.legibleBodyFontName)
        case .alegreya: return .custom("Alegreya")
        case .besley: return .custom("Besley")
        case .openDyslexic: return .custom(FontRegistration.dyslexiaBodyFamily)
        }
    }
}

enum ReaderFontChoice: Hashable {
    case preset(ReaderFontPreset)
    case installed(InstalledReaderFont)

    private static let installedPrefix = "installed:"

    init?(storedValue: String) {
        if let preset = ReaderFontPreset(rawValue: storedValue) {
            self = .preset(preset)
        } else if storedValue.hasPrefix(Self.installedPrefix) {
            let name = String(storedValue.dropFirst(Self.installedPrefix.count))
            guard !name.isEmpty else { return nil }
            let displayName = NSFont(name: name, size: NSFont.systemFontSize)?.displayName ?? name
            self = .installed(InstalledReaderFont(postScriptName: name, displayName: displayName))
        } else {
            return nil
        }
    }

    var storedValue: String {
        switch self {
        case .preset(let preset): return preset.rawValue
        case .installed(let font): return Self.installedPrefix + font.postScriptName
        }
    }

    var markdownFamily: FontProperties.Family {
        switch self {
        case .preset(let preset): return preset.markdownFamily
        case .installed(let font): return .custom(font.postScriptName)
        }
    }

    var codeFontName: String? {
        self == .preset(.atkinson) ? FontRegistration.legibleMonoFontName : nil
    }

    var headingWeight: Font.Weight {
        self == .preset(.openDyslexic) ? .regular : .semibold
    }

    var strongWeight: Font.Weight {
        self == .preset(.openDyslexic) ? .bold : .semibold
    }

    func previewFont(size: CGFloat) -> Font {
        switch markdownFamily {
        case .system(let design): return .system(size: size, design: design)
        case .custom(let name): return .custom(name, size: size)
        }
    }
}

/// Persistent reader appearance. The rendering palette is derived from the
/// selected background.
@MainActor
final class AppearancePreferences: ObservableObject {
    static let fontScaleStep = 0.10
    static let fontScaleMin = 0.60
    static let fontScaleMax = 2.50

    private static let fontKey = "mdv_reader_font"
    private static let mathFontKey = "mdv_reader_math_font"
    private static let fontSizeKey = "mdv_reader_font_size"
    private static let columnWidthKey = "mdv_reader_column_width"
    private static let justifyParagraphsKey = "mdv_reader_justify_paragraphs"
    private static let backgroundKey = "mdv_reader_background"
    private static let fontScaleKey = "mdv_font_scale"

    private static let defaultFont: ReaderFontChoice = .preset(.system)
    private static let defaultMathFont: MathFont = .latinModernFont
    private static let defaultFontSize = 16.0
    private static let defaultColumnWidth = 860.0
    private static let defaultBackgroundHex = "#FFFFFF"

    private let defaults: UserDefaults
    private var storedBackgroundHex: String
    private var markdownThemeCache: [String: Theme] = [:]

    @Published var fontChoice: ReaderFontChoice {
        didSet {
            guard fontChoice != oldValue else { return }
            defaults.set(fontChoice.storedValue, forKey: Self.fontKey)
            rebuildStyle()
        }
    }

    @Published var mathFont: MathFont {
        didSet {
            guard mathFont != oldValue else { return }
            defaults.set(mathFont.rawValue, forKey: Self.mathFontKey)
        }
    }

    @Published var baseFontSize: Double {
        didSet {
            let clamped = min(max(baseFontSize, 12), 28)
            if clamped != baseFontSize {
                baseFontSize = clamped
                return
            }
            guard baseFontSize != oldValue else { return }
            defaults.set(baseFontSize, forKey: Self.fontSizeKey)
            rebuildStyle()
        }
    }

    @Published var columnWidth: Double {
        didSet {
            let clamped = min(max(columnWidth, 480), 1_400)
            if clamped != columnWidth {
                columnWidth = clamped
                return
            }
            guard columnWidth != oldValue else { return }
            defaults.set(columnWidth, forKey: Self.columnWidthKey)
            rebuildStyle()
        }
    }

    @Published var justifyParagraphs: Bool {
        didSet {
            guard justifyParagraphs != oldValue else { return }
            defaults.set(justifyParagraphs, forKey: Self.justifyParagraphsKey)
            rebuildStyle()
        }
    }

    @Published var backgroundColor: Color {
        didSet {
            let hex = Self.hexString(for: backgroundColor)
            guard hex != storedBackgroundHex else { return }
            storedBackgroundHex = hex
            defaults.set(hex, forKey: Self.backgroundKey)
            rebuildStyle()
        }
    }

    @Published private(set) var current: ReaderStyle
    @Published private(set) var fontScale: Double

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        let font = defaults.string(forKey: Self.fontKey)
            .flatMap(ReaderFontChoice.init(storedValue:)) ?? Self.defaultFont
        let mathFont = defaults.string(forKey: Self.mathFontKey)
            .flatMap(MathFont.init(rawValue:)) ?? Self.defaultMathFont
        let savedSize = defaults.object(forKey: Self.fontSizeKey) as? Double
        let fontSize = min(max(savedSize ?? Self.defaultFontSize, 12), 28)
        let savedColumnWidth = defaults.object(forKey: Self.columnWidthKey) as? Double
        let columnWidth = min(max(savedColumnWidth ?? Self.defaultColumnWidth, 480), 1_400)
        let justifyParagraphs = defaults.bool(forKey: Self.justifyParagraphsKey)
        let backgroundHex = defaults.string(forKey: Self.backgroundKey) ?? Self.defaultBackgroundHex
        let background = Self.color(from: backgroundHex) ?? Self.color(from: Self.defaultBackgroundHex)!
        let savedScale = defaults.object(forKey: Self.fontScaleKey) as? Double ?? 1.0
        let scale = Self.clampScale(savedScale)

        self.fontChoice = font
        self.mathFont = mathFont
        self.baseFontSize = fontSize
        self.columnWidth = columnWidth
        self.justifyParagraphs = justifyParagraphs
        self.backgroundColor = background
        self.storedBackgroundHex = Self.hexString(for: background)
        self.fontScale = scale
        self.current = Self.makeStyle(
            fontChoice: font,
            baseFontSize: fontSize,
            columnWidth: columnWidth,
            justifyParagraphs: justifyParagraphs,
            backgroundColor: background,
            backgroundHex: Self.hexString(for: background)
        )
    }

    func zoomIn() { setFontScale(fontScale + Self.fontScaleStep) }
    func zoomOut() { setFontScale(fontScale - Self.fontScaleStep) }
    func resetZoom() { setFontScale(1.0) }

    func restoreDefaults() {
        fontChoice = Self.defaultFont
        mathFont = Self.defaultMathFont
        baseFontSize = Self.defaultFontSize
        columnWidth = Self.defaultColumnWidth
        justifyParagraphs = false
        backgroundColor = Self.color(from: Self.defaultBackgroundHex)!
    }

    func resolvedMarkdownTheme() -> Theme {
        let key = "\(current.id)|\(Int((fontScale * 10).rounded()))"
        if let cached = markdownThemeCache[key] { return cached }
        let built = current.markdownTheme(scale: fontScale)
        markdownThemeCache[key] = built
        return built
    }

    private func rebuildStyle() {
        current = Self.makeStyle(
            fontChoice: fontChoice,
            baseFontSize: baseFontSize,
            columnWidth: columnWidth,
            justifyParagraphs: justifyParagraphs,
            backgroundColor: backgroundColor,
            backgroundHex: storedBackgroundHex
        )
        markdownThemeCache.removeAll(keepingCapacity: true)
    }

    private func setFontScale(_ value: Double) {
        let snapped = (Self.clampScale(value) * 10).rounded() / 10
        guard snapped != fontScale else { return }
        fontScale = snapped
        defaults.set(snapped, forKey: Self.fontScaleKey)
    }

    private static func clampScale(_ value: Double) -> Double {
        min(max(value, fontScaleMin), fontScaleMax)
    }

    private static func makeStyle(
        fontChoice: ReaderFontChoice,
        baseFontSize: Double,
        columnWidth: Double,
        justifyParagraphs: Bool,
        backgroundColor: Color,
        backgroundHex: String
    ) -> ReaderStyle {
        let background = NSColor(backgroundColor).usingColorSpace(.sRGB)
            ?? NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        let isDark = relativeLuminance(of: background) < 0.36
        let foreground = isDark
            ? NSColor(srgbRed: 0.92, green: 0.93, blue: 0.95, alpha: 1)
            : NSColor(srgbRed: 0.06, green: 0.06, blue: 0.07, alpha: 1)
        let secondarySurface = background.mixed(with: foreground, amount: isDark ? 0.08 : 0.045)
        let border = background.mixed(with: foreground, amount: isDark ? 0.20 : 0.14)

        return ReaderStyle(
            id: "\(fontChoice.storedValue)|\(Int((baseFontSize * 10).rounded()))|\(Int(columnWidth))|\(justifyParagraphs)|\(backgroundHex)",
            isDark: isDark,
            background: Color(background),
            secondaryBackground: Color(secondarySurface),
            text: Color(foreground),
            secondaryText: Color(foreground.withAlphaComponent(0.72)),
            tertiaryText: Color(foreground.withAlphaComponent(0.50)),
            heading: Color(foreground),
            link: .accentColor,
            strong: Color(foreground),
            border: Color(border),
            divider: Color(border),
            blockquoteBar: Color(border),
            bodyFontFamily: fontChoice.markdownFamily,
            codeFontName: fontChoice.codeFontName,
            baseFontSize: CGFloat(baseFontSize),
            justifyParagraphs: justifyParagraphs,
            articleMaxWidth: CGFloat(columnWidth),
            headingFontWeight: fontChoice.headingWeight,
            strongFontWeight: fontChoice.strongWeight,
            accent: .accentColor
        )
    }

    private static func relativeLuminance(of color: NSColor) -> CGFloat {
        func linear(_ value: CGFloat) -> CGFloat {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(color.redComponent)
            + 0.7152 * linear(color.greenComponent)
            + 0.0722 * linear(color.blueComponent)
    }

    private static func color(from hex: String) -> Color? {
        var raw = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.hasPrefix("#") { raw.removeFirst() }
        guard raw.count == 6, let value = UInt32(raw, radix: 16) else { return nil }
        return Color(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    private static func hexString(for color: Color) -> String {
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else {
            return defaultBackgroundHex
        }
        let red = Int((rgb.redComponent * 255).rounded())
        let green = Int((rgb.greenComponent * 255).rounded())
        let blue = Int((rgb.blueComponent * 255).rounded())
        return String(format: "#%02X%02X%02X", red, green, blue)
    }
}

struct ReaderPreferencesView: View {
    @EnvironmentObject private var appearance: AppearancePreferences
    @State private var showingInstalledFonts = false

    private var installedFont: InstalledReaderFont? {
        if case .installed(let font) = appearance.fontChoice { return font }
        return nil
    }

    var body: some View {
        Form {
            Section("Reading") {
                HStack {
                    Picker("Text font", selection: $appearance.fontChoice) {
                        ForEach(ReaderFontPreset.allCases) { preset in
                            Text(preset.displayName).tag(ReaderFontChoice.preset(preset))
                        }
                        if let installedFont {
                            Text(installedFont.displayName).tag(ReaderFontChoice.installed(installedFont))
                        }
                    }
                    Button("Browse Fonts…") {
                        showingInstalledFonts = true
                    }
                }

                Picker("Math font", selection: $appearance.mathFont) {
                    ForEach(MathFont.allCases) { font in
                        Text(font.displayName).tag(font)
                    }
                }

                HStack {
                    Text("Font size")
                    Slider(value: $appearance.baseFontSize, in: 12...28, step: 1)
                    Text("\(Int(appearance.baseFontSize)) pt")
                        .monospacedDigit()
                        .frame(width: 42, alignment: .trailing)
                }

                HStack {
                    Text("Text column width")
                    Slider(value: $appearance.columnWidth, in: 480...1_400, step: 20)
                    Text("\(Int(appearance.columnWidth)) pt")
                        .monospacedDigit()
                        .frame(width: 58, alignment: .trailing)
                }

                Toggle("Justify paragraphs", isOn: $appearance.justifyParagraphs)

                ColorPicker(
                    "Background",
                    selection: $appearance.backgroundColor,
                    supportsOpacity: false
                )
            }

            Section("Preview") {
                Text("The quick brown fox jumps over the lazy dog.")
                    .font(appearance.fontChoice.previewFont(size: CGFloat(appearance.baseFontSize)))
                    .foregroundStyle(appearance.current.text)
                    .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                    .padding(.horizontal, 12)
                    .background(appearance.current.background)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(appearance.current.border, lineWidth: 0.5)
                    }
            }

            HStack {
                Spacer()
                Button("Restore Defaults") {
                    appearance.restoreDefaults()
                }
            }
        }
        .formStyle(.grouped)
        .padding(16)
        .frame(width: 440)
        .sheet(isPresented: $showingInstalledFonts) {
            InstalledFontPicker { font in
                appearance.fontChoice = .installed(font)
            }
        }
    }
}

private extension NSColor {
    func mixed(with other: NSColor, amount: CGFloat) -> NSColor {
        let amount = min(max(amount, 0), 1)
        return NSColor(
            srgbRed: redComponent + (other.redComponent - redComponent) * amount,
            green: greenComponent + (other.greenComponent - greenComponent) * amount,
            blue: blueComponent + (other.blueComponent - blueComponent) * amount,
            alpha: alphaComponent + (other.alphaComponent - alphaComponent) * amount
        )
    }
}

/// Maps tree-sitter capture names to colors. Slots cover the common
/// `highlights.scm` capture vocabulary (`@keyword`, `@string`, …);
/// unmapped captures fall back to `plain`.
struct CodePalette: Hashable {
    /// Optional override for the code-block background. `nil` means
    /// inherit `ReaderStyle.secondaryBackground`.
    let background: Color?

    let plain: Color
    let keyword: Color
    let string: Color
    let number: Color
    let comment: Color
    let type: Color
    let function: Color
    let attribute: Color
    let variable: Color
    let constant: Color
    let operatorColor: Color

    /// Reserved for the line-number gutter (Phase 3).
    let lineNumber: Color
    /// Reserved for the find-current-match line tint (Phase 3).
    let lineHighlight: Color

    /// Reserved for diff blocks (Phase 5).
    let diffAdd: Color
    let diffRemove: Color
    let diffAddBg: Color
    let diffRemoveBg: Color
}

extension CodePalette {
    /// GitHub Light syntax — canonical reference for light appearance. Used by
    /// any light theme that doesn't ship its own palette.
    static let githubLightDefault = CodePalette(
        background: nil,
        plain:        Color(rgba: 0x1F2328FF),
        keyword:      Color(rgba: 0xCF222EFF),  // red
        string:       Color(rgba: 0x0A3069FF),  // deep blue
        number:       Color(rgba: 0x0550AEFF),
        comment:      Color(rgba: 0x6E7781FF),  // grey, italic in render
        type:         Color(rgba: 0x953800FF),  // orange-brown
        function:     Color(rgba: 0x8250DFFF),  // purple
        attribute:    Color(rgba: 0x116329FF),  // green
        variable:     Color(rgba: 0x1F2328FF),
        constant:     Color(rgba: 0x0550AEFF),
        operatorColor:Color(rgba: 0xCF222EFF),
        lineNumber:   Color(rgba: 0x8C959FFF),
        lineHighlight:Color(rgba: 0xFFF8C5FF),
        diffAdd:      Color(rgba: 0x1A7F37FF),
        diffRemove:   Color(rgba: 0xCF222EFF),
        diffAddBg:    Color(rgba: 0xDAFBE1FF),
        diffRemoveBg: Color(rgba: 0xFFEBE9FF)
    )

    /// One Dark syntax — canonical reference for dark appearance.
    static let oneDarkDefault = CodePalette(
        background: nil,
        plain:        Color(rgba: 0xABB2BFFF),
        keyword:      Color(rgba: 0xC678DDFF),  // purple
        string:       Color(rgba: 0x98C379FF),  // green
        number:       Color(rgba: 0xD19A66FF),  // orange
        comment:      Color(rgba: 0x7F848EFF),
        type:         Color(rgba: 0xE5C07BFF),  // yellow
        function:     Color(rgba: 0x61AFEFFF),  // blue
        attribute:    Color(rgba: 0xD19A66FF),
        variable:     Color(rgba: 0xE06C75FF),  // soft red
        constant:     Color(rgba: 0xD19A66FF),
        operatorColor:Color(rgba: 0xC678DDFF),
        lineNumber:   Color(rgba: 0x636D83FF),
        lineHighlight:Color(rgba: 0x3E4451FF),
        diffAdd:      Color(rgba: 0x98C379FF),
        diffRemove:   Color(rgba: 0xE06C75FF),
        diffAddBg:    Color(rgba: 0x1E3A2BFF),
        diffRemoveBg: Color(rgba: 0x3E1C20FF)
    )

}

extension ReaderStyle {
    /// Builds the MarkdownUI style from the selected reader preferences.
    /// Heading sizes are em-relative so they scale automatically with body;
    /// per-element point spacing is left as-is to match browser-style zoom
    /// (text grows but the column doesn't change shape).
    func markdownTheme(scale: CGFloat) -> Theme {
        let bg = self.background
        let sbg = self.secondaryBackground
        let txt = self.text
        let stxt = self.secondaryText
        let ttxt = self.tertiaryText
        let lnk = self.link
        let bdr = self.border
        let div = self.divider
        let bqBar = self.blockquoteBar
        let head = self.heading
        let strong = self.strong

        let family = self.bodyFontFamily
        let codeFontName = self.codeFontName
        let bodySize = self.baseFontSize * scale
        let lineEm = self.paragraphLineSpacingEm
        let h1 = self.h1SizeEm
        let h2 = self.h2SizeEm
        let h3 = self.h3SizeEm
        let h1Rule = self.showH1Rule
        let h2Rule = self.showH2Rule
        let pBottom = self.paragraphBottomSpacing
        let h1Top = self.h1TopSpacing
        let h1Bottom = self.h1BottomSpacing
        let h2Top = self.h2TopSpacing
        let h2Bottom = self.h2BottomSpacing
        let h3Top = self.h3TopSpacing
        let h3Bottom = self.h3BottomSpacing
        let headWeight = self.headingFontWeight
        let strongWeight = self.strongFontWeight
        let justifiedStyle = justifyParagraphs ? JustifiedParagraphStyle(reader: self, size: bodySize) : nil

        return Theme()
            .text {
                FontFamily(family)
                ForegroundColor(txt)
                BackgroundColor(bg)
                FontSize(bodySize)
            }
            .code {
                if let codeFontName {
                    FontFamily(.custom(codeFontName))
                } else {
                    FontFamilyVariant(.monospaced)
                }
                FontSize(.em(0.90))                     // up from 0.85 — inline code at body × 0.85 reads small next to a serif body and at our usual sans body sizes
                BackgroundColor(sbg)
            }
            .strong {
                FontWeight(strongWeight)
                ForegroundColor(strong)
            }
            .link {
                ForegroundColor(lnk)
            }
            .heading1 { configuration in
                VStack(alignment: .leading, spacing: 0) {
                    configuration.label
                        .relativePadding(.bottom, length: .em(0.3))
                        .relativeLineSpacing(.em(0.125))
                        .markdownMargin(top: h1Top, bottom: h1Bottom)
                        .markdownTextStyle {
                            FontWeight(headWeight)
                            FontSize(.em(h1))
                            ForegroundColor(head)
                        }
                    if h1Rule { Divider().overlay(div) }
                }
            }
            .heading2 { configuration in
                VStack(alignment: .leading, spacing: 0) {
                    configuration.label
                        .relativePadding(.bottom, length: .em(0.3))
                        .relativeLineSpacing(.em(0.125))
                        .markdownMargin(top: h2Top, bottom: h2Bottom)
                        .markdownTextStyle {
                            FontWeight(headWeight)
                            FontSize(.em(h2))
                            ForegroundColor(head)
                        }
                    if h2Rule { Divider().overlay(div) }
                }
            }
            .heading3 { configuration in
                configuration.label
                    .relativeLineSpacing(.em(0.125))
                    .markdownMargin(top: h3Top, bottom: h3Bottom)
                    .markdownTextStyle {
                        FontWeight(headWeight)
                        FontSize(.em(h3))
                        ForegroundColor(head)
                    }
            }
            .heading4 { configuration in
                configuration.label
                    .relativeLineSpacing(.em(0.125))
                    .markdownMargin(top: 24, bottom: 16)
                    .markdownTextStyle {
                        FontWeight(headWeight)
                        ForegroundColor(head)
                    }
            }
            .heading5 { configuration in
                configuration.label
                    .relativeLineSpacing(.em(0.125))
                    .markdownMargin(top: 24, bottom: 16)
                    .markdownTextStyle {
                        FontWeight(headWeight)
                        FontSize(.em(0.875))
                        ForegroundColor(head)
                    }
            }
            .heading6 { configuration in
                configuration.label
                    .relativeLineSpacing(.em(0.125))
                    .markdownMargin(top: 24, bottom: 16)
                    .markdownTextStyle {
                        FontWeight(headWeight)
                        FontSize(.em(0.85))
                        ForegroundColor(ttxt)
                    }
            }
            .paragraph { configuration in
                Group {
                    if let justifiedStyle {
                        JustifiedParagraph(configuration: configuration, style: justifiedStyle)
                    } else {
                        configuration.label
                            .fixedSize(horizontal: false, vertical: true)
                            .relativeLineSpacing(.em(lineEm))
                    }
                }
                .markdownMargin(top: 0, bottom: pBottom)
            }
            .blockquote { configuration in
                HStack(spacing: 0) {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(bqBar)
                        .relativeFrame(width: .em(0.2))
                    configuration.label
                        .markdownTextStyle { ForegroundColor(stxt) }
                        .environment(\.readerParagraphColor, stxt)
                        .relativePadding(.horizontal, length: .em(1))
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .codeBlock { configuration in
                // CodeBlockChrome owns the scroll/wrap container, the
                // language label, the hover toolbar, and the right-click
                // menu. Font + colors are set inside MDVCodeSyntaxHighlighter —
                // the configuration.label here is the Text we produced and we
                // don't apply markdownTextStyle font/size on top of it.
                CodeBlockChrome(configuration: configuration, theme: self)
                    .markdownMargin(top: 0, bottom: 16)
            }
            .listItem { configuration in
                configuration.label
                    .markdownMargin(top: .em(0.25))
            }
            .taskListMarker { configuration in
                // Quieter than MarkdownUI's gitHub default (Color.checkbox /
                // Color.checkboxBackground), but checked vs unchecked has to
                // remain legible at a glance. Checked: filled square at body
                // color, opacity .75. Unchecked: empty square at tertiary
                // color, opacity .40. The opacity + color delta does the
                // distinguishing work, not the SF Symbol shape alone.
                if configuration.isCompleted {
                    Image(systemName: "checkmark.square.fill")
                        .font(.system(size: 12.5))
                        .foregroundStyle(txt.opacity(0.75))
                        .baselineOffset(1)
                        .relativeFrame(minWidth: .em(1.5), alignment: .trailing)
                } else {
                    Image(systemName: "square")
                        .font(.system(size: 12.5))
                        .foregroundStyle(ttxt.opacity(0.40))
                        .baselineOffset(1)
                        .relativeFrame(minWidth: .em(1.5), alignment: .trailing)
                }
            }
            .table { configuration in
                configuration.label
                    .fixedSize(horizontal: false, vertical: true)
                    .markdownTableBorderStyle(.init(color: bdr))
                    .markdownTableBackgroundStyle(.alternatingRows(bg, sbg))
                    .markdownMargin(top: 0, bottom: 16)
            }
            .tableCell { configuration in
                configuration.label
                    .markdownTextStyle {
                        if configuration.row == 0 {
                            FontWeight(.semibold)
                        }
                        BackgroundColor(nil)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 13)
                    .relativeLineSpacing(.em(0.25))
            }
            .thematicBreak {
                Divider()
                    .relativeFrame(height: .em(0.25))
                    .overlay(bdr)
                    .markdownMargin(top: 24, bottom: 24)
            }
    }
}
