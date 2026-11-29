import AppKit
import MarkdownUI
import SwiftUI

private enum ParagraphColorKey: EnvironmentKey {
    static let defaultValue: Color? = nil
}

private enum ParagraphFindKey: EnvironmentKey {
    static let defaultValue: ParagraphFindHighlight? = nil
}

private enum JustifiedParagraphContentKey: EnvironmentKey {
    static let defaultValue: [JustifiedParagraphContent] = []
}

extension EnvironmentValues {
    var readerParagraphColor: Color? {
        get { self[ParagraphColorKey.self] }
        set { self[ParagraphColorKey.self] = newValue }
    }

    var readerParagraphFind: ParagraphFindHighlight? {
        get { self[ParagraphFindKey.self] }
        set { self[ParagraphFindKey.self] = newValue }
    }

    fileprivate var readerJustifiedParagraphs: [JustifiedParagraphContent] {
        get { self[JustifiedParagraphContentKey.self] }
        set { self[JustifiedParagraphContentKey.self] = newValue }
    }
}

struct ParagraphFindHighlight: Equatable {
    let query: String
    let isCurrent: Bool
}

struct JustifiedParagraphStyle: Equatable {
    let paragraph: NSParagraphStyle
    let regular: NSFont
    let italic: NSFont
    let strong: NSFont
    let strongItalic: NSFont
    let code: NSFont
    let textColor: NSColor
    let codeBackground: NSColor
    let linkColor: NSColor

    init(reader: ReaderStyle, size: CGFloat) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .justified
        paragraph.lineSpacing = size * reader.paragraphLineSpacingEm
        paragraph.paragraphSpacing = paragraph.lineSpacing
        self.paragraph = paragraph.copy() as! NSParagraphStyle

        let strongWeight: NSFont.Weight = reader.strongFontWeight == .bold ? .bold : .semibold
        regular = Self.font(family: reader.bodyFontFamily, size: size, weight: .regular)
        strong = Self.font(family: reader.bodyFontFamily, size: size, weight: strongWeight)
        italic = NSFontManager.shared.convert(regular, toHaveTrait: .italicFontMask)
        strongItalic = NSFontManager.shared.convert(strong, toHaveTrait: .italicFontMask)
        let codeSize = size * 0.90
        code = reader.codeFontName.flatMap { NSFont(name: $0, size: codeSize) }
            ?? .monospacedSystemFont(ofSize: codeSize, weight: .regular)
        textColor = NSColor(reader.text)
        codeBackground = NSColor(reader.secondaryBackground)
        linkColor = NSColor(reader.link)
    }

    private static func font(family: FontProperties.Family, size: CGFloat, weight: NSFont.Weight) -> NSFont {
        let system = NSFont.systemFont(ofSize: size, weight: weight)
        switch family {
        case .system(.monospaced):
            return .monospacedSystemFont(ofSize: size, weight: weight)
        case .system(.serif):
            return system.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: size) } ?? system
        case .system(.rounded):
            return system.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? system
        case .system:
            return system
        case .custom(let name):
            let base = NSFont(name: name, size: size) ?? system
            guard weight != .regular, let familyName = base.familyName else { return base }
            var traits = base.fontDescriptor.object(forKey: .traits) as? [NSFontDescriptor.TraitKey: Any] ?? [:]
            traits[.weight] = weight.rawValue
            let descriptor = NSFontDescriptor(fontAttributes: [
                .family: familyName,
                .traits: traits,
            ])
            return NSFont(descriptor: descriptor, size: size) ?? base
        }
    }
}

private struct JustifiedParagraphContent {
    let markdown: MarkdownContent
    let text: AttributedString

    static func parse(_ source: String) -> [Self] {
        guard !Task.isCancelled, let parsed = try? AttributedString(
            markdown: source,
            options: .init(appliesSourcePositionAttributes: true)
        ) else { return [] }
        let lines = source.components(separatedBy: "\n")

        return parsed.runs[\.presentationIntent].compactMap { intent, range -> Self? in
            guard !Task.isCancelled else { return nil }
            guard let paragraph = intent?.components.first, paragraph.kind == .paragraph else { return nil }
            var text = AttributedString(parsed[range])
            // MarkdownUI supplies the image layout and math attachments.
            guard !text.characters.isEmpty, !text.runs.contains(where: {
                $0.imageURL != nil || $0.inlinePresentationIntent?.contains(.inlineHTML) == true
            }) else { return nil }
            let positions = text.runs.compactMap(\.markdownSourcePosition)
            guard let first = positions.first, let last = positions.last,
                  first.startLine > 0, last.endLine >= first.startLine, last.endLine <= lines.count else { return nil }
            // Match the source span to the paragraph that MarkdownUI actually
            // rendered. Keep its label if the parsers disagree on the block.
            let paragraphSource = lines[(first.startLine - 1)..<last.endLine].joined(separator: "\n")
            var markdown = MarkdownContent(paragraphSource)
            while let children = markdown.childContent { markdown = children }

            // Foundation renders task markers as text. MarkdownUI supplies the checkbox.
            if first.startColumn > 0,
               intent?.components.contains(where: { component in
                   if case .listItem = component.kind { return true }
                   return false
               }) == true {
                let marker = String(decoding: lines[first.startLine - 1].utf8.dropFirst(first.startColumn - 1).prefix(4), as: UTF8.self)
                if ["[ ] ", "[x] ", "[X] "].contains(marker), text.characters.starts(with: marker) {
                    let end = text.characters.index(text.startIndex, offsetBy: marker.count)
                    text.removeSubrange(text.startIndex..<end)
                }
            }
            return Self(markdown: markdown, text: text)
        }
    }
}

struct JustifiedParagraphs: ViewModifier {
    let source: String?
    @State private var parsed: (source: String, paragraphs: [JustifiedParagraphContent])?

    func body(content: Content) -> some View {
        if let source {
            content
                .environment(\.readerJustifiedParagraphs, parsed?.source == source ? parsed?.paragraphs ?? [] : [])
                .task(id: source) {
                    guard parsed?.source != source else { return }
                    let parse = Task.detached { JustifiedParagraphContent.parse(source) }
                    let paragraphs = await withTaskCancellationHandler {
                        await parse.value
                    } onCancel: {
                        parse.cancel()
                    }
                    guard !Task.isCancelled else { return }
                    parsed = (source, paragraphs)
                }
        } else {
            content
        }
    }
}

struct JustifiedParagraph: View {
    let configuration: BlockConfiguration
    let style: JustifiedParagraphStyle

    @Environment(\.readerJustifiedParagraphs) private var paragraphs
    @Environment(\.readerParagraphColor) private var color
    @Environment(\.readerParagraphFind) private var find

    var body: some View {
        if let paragraph = paragraphs.first(where: { $0.markdown == configuration.content }) {
            JustifiedText(text: paragraph.text, style: style, color: color, find: find)
                .alignmentGuide(.firstTextBaseline) { _ in ceil(style.regular.ascender) }
        } else {
            configuration.label
                .fixedSize(horizontal: false, vertical: true)
                .lineSpacing(style.paragraph.lineSpacing)
        }
    }
}

private struct JustifiedText: NSViewRepresentable {
    let text: AttributedString
    let style: JustifiedParagraphStyle
    let color: Color?
    let find: ParagraphFindHighlight?
    @Environment(\.openURL) private var openURL

    func makeNSView(context: Context) -> NSTextView {
        let view = NSTextView(usingTextLayoutManager: false)
        view.isEditable = false
        view.isSelectable = true
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.delegate = context.coordinator
        return view
    }

    func updateNSView(_ view: NSTextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.openURL = openURL
        let content = RenderContent(text: text, style: style, color: color, find: find)
        guard coordinator.content != content else { return }
        coordinator.content = content
        view.linkTextAttributes = [.foregroundColor: style.linkColor]
        view.textStorage?.setAttributedString(styledText())
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView view: NSTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0,
              let container = view.textContainer, let layout = view.layoutManager else { return nil }
        container.containerSize = CGSize(width: width, height: .greatestFiniteMagnitude)
        layout.ensureLayout(for: container)
        return CGSize(width: width, height: ceil(layout.usedRect(for: container).height))
    }

    struct RenderContent: Equatable {
        let text: AttributedString
        let style: JustifiedParagraphStyle
        let color: Color?
        let find: ParagraphFindHighlight?
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var openURL: OpenURLAction?
        var content: RenderContent?

        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
            guard let url = link as? URL, let openURL else { return false }
            openURL(url)
            return true
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    private func styledText() -> NSAttributedString {
        let result = NSMutableAttributedString()
        let foreground = color.map(NSColor.init) ?? style.textColor
        for run in text.runs {
            let intent = run.inlinePresentationIntent ?? []
            let isCode = intent.contains(.code)
            let isStrong = intent.contains(.stronglyEmphasized)
            let isItalic = intent.contains(.emphasized)
            let font: NSFont
            switch (isCode, isStrong, isItalic) {
            case (true, _, _): font = style.code
            case (_, true, true): font = style.strongItalic
            case (_, true, false): font = style.strong
            case (_, false, true): font = style.italic
            default: font = style.regular
            }
            var attributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: foreground,
                .paragraphStyle: style.paragraph,
            ]
            if isCode { attributes[.backgroundColor] = style.codeBackground }
            if intent.contains(.strikethrough) { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            if let link = run.link { attributes[.link] = link }
            result.append(NSAttributedString(string: String(text[run.range].characters), attributes: attributes))
        }
        if let find, !find.query.isEmpty {
            let string = result.string as NSString
            let highlight = NSColor.systemYellow.withAlphaComponent(find.isCurrent ? 0.55 : 0.32)
            var remaining = NSRange(location: 0, length: string.length)
            while remaining.length > 0 {
                let match = string.range(of: find.query, options: .caseInsensitive, range: remaining)
                guard match.location != NSNotFound, match.length > 0 else { break }
                result.addAttribute(.backgroundColor, value: highlight, range: match)
                remaining = NSRange(location: NSMaxRange(match), length: string.length - NSMaxRange(match))
            }
        }
        return result
    }
}
