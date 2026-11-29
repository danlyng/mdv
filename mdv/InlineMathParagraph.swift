import SwiftUI

struct InlineMathTextStyle: Equatable {
    let bodyFont: Font
    let codeFont: Font
    let strongWeight: Font.Weight
    let text: Color
    let strong: Color
    let codeBackground: Color
    let link: Color
    let lineSpacing: CGFloat

    init(reader: ReaderStyle, size: CGFloat) {
        let textSize = size.rounded()
        switch reader.bodyFontFamily {
        case .system(let design): bodyFont = .system(size: textSize, design: design)
        case .custom(let name): bodyFont = .custom(name, fixedSize: textSize)
        }
        let codeSize = (size * 0.90).rounded()
        if let name = reader.codeFontName {
            codeFont = .custom(name, fixedSize: codeSize)
        } else {
            codeFont = .system(size: codeSize, design: .monospaced)
        }
        strongWeight = reader.strongFontWeight
        text = reader.text
        strong = reader.strong
        codeBackground = reader.secondaryBackground
        link = reader.link
        lineSpacing = textSize * reader.paragraphLineSpacingEm
    }

    func prose(_ source: AttributedSubstring) -> Text {
        var styled = AttributedString(source)
        for run in styled.runs {
            let intent = run.inlinePresentationIntent ?? []
            let isCode = intent.contains(.code)
            let isStrong = intent.contains(.stronglyEmphasized)
            var font = isCode ? codeFont : bodyFont
            if isStrong { font = font.weight(strongWeight) }
            if intent.contains(.emphasized) { font = font.italic() }
            styled[run.range].inlinePresentationIntent = intent.subtracting([.code, .stronglyEmphasized, .emphasized])
            styled[run.range].swiftUI.font = font
            if isCode { styled[run.range].swiftUI.backgroundColor = codeBackground }
            if run.link != nil {
                styled[run.range].swiftUI.foregroundColor = link
            } else if isStrong {
                styled[run.range].swiftUI.foregroundColor = strong
            }
        }
        return Text(styled)
    }
}

struct InlineMathParagraph<Fallback: View>: View {
    let text: AttributedString
    let style: InlineMathTextStyle
    let color: Color?
    let provider: MathInlineImageProvider
    let fallback: Fallback

    @State private var rendered: (input: RenderInput, text: Text)?

    var body: some View {
        let input = RenderInput(text: text, style: style, provider: provider)
        Group {
            if let rendered, rendered.input == input {
                rendered.text
                    .font(style.bodyFont)
                    .foregroundStyle(color ?? style.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(style.lineSpacing)
            } else {
                fallback
            }
        }
        .task(id: input) {
            var line = Text(verbatim: "")
            for (url, range) in text.runs[\.imageURL] {
                guard !Task.isCancelled else { return }
                let part: Text
                if let url, let math = MathMarkdown.decode(url) {
                    part = await provider.inlineText(latex: math.latex)
                } else {
                    part = style.prose(text[range])
                }
                line = Text("\(line)\(part)")
            }
            guard !Task.isCancelled else { return }
            rendered = (input, line)
        }
    }

    private struct RenderInput: Equatable {
        let text: AttributedString
        let style: InlineMathTextStyle
        let provider: MathInlineImageProvider
    }
}
