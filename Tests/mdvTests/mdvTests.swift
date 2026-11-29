import Testing
import Foundation
@testable import mdv

struct MathTests {
    @Test func inlineAndDisplay() {
        let expressions = MathMarkdown.expressions(in: #"An $x^2$ and $$\frac{a}{b}$$."#)
        #expect(expressions.map(\.latex) == ["x^2", #"\frac{a}{b}"#])
        #expect(expressions.map(\.display) == [false, true])
    }

    @Test func multiline() {
        let source = "$$\na+b\n\nc+d\n$$"
        #expect(MathMarkdown.expressions(in: source).count == 1)
        #expect(MathMarkdown.replacingMath(in: source).contains("mdv-math://display/"))
    }

    @Test(arguments: [#"`$x$`"#, "```latex\n$x$\n\n$$y$$\n```", "~~~\n$x$\n~~~", #"\$x\$"#, "    $x$", #"$unclosed"#, #"Costs $5 and $10."#, #"[link](https://example.com/$x$)"#, #"``code `$x$` code``"#])
    func literalContexts(source: String) {
        #expect(MathMarkdown.expressions(in: source).isEmpty)
    }

    @Test func roundTrip() {
        let source = #"\frac{a_1}{b^2} + \text{a/b}"#
        let encoded = Data(source.utf8).base64EncodedString()
        let decoded = MathMarkdown.decode(URL(string: "mdv-math://inline/\(encoded)")!)
        #expect(decoded?.latex == source)
        #expect(decoded?.display == false)
    }

    @Test func rasterAndFallback() async {
        for latex in [#"\frac{-b \pm \sqrt{b^2-4ac}}{2a}"#, #"\invalidcommand{x}"#] {
            let image = await MathRenderer.shared.image(latex: latex, display: true, fontSize: 18)
            #expect(image.size.width > 0)
            #expect(image.size.height > 0)
            #expect(!image.representations.isEmpty)
        }
    }

    @Test(arguments: [false, true])
    func rasterCacheTracksMathFont(display: Bool) async {
        let latex = #"\sum_{i=1}^{n}\frac{a_i}{\sqrt{1+x^2}}"#
        let renderer = MathRenderer()
        let latin = await renderer.image(latex: latex, display: display, fontSize: 18)
        let fira = await renderer.image(latex: latex, display: display, fontSize: 18, font: .firaFont)
        let cachedFira = await renderer.image(latex: latex, display: display, fontSize: 18, font: .firaFont)
        #expect(latin.tiffRepresentation != fira.tiffRepresentation)
        #expect(fira === cachedFira)
    }

    @Test func inlineMathImageRecordsItsDescent() async {
        let latex = #"x_{i_j}"#
        let inline = await MathRenderer.shared.image(latex: latex, display: false, fontSize: 24)
        let display = await MathRenderer.shared.image(latex: latex, display: true, fontSize: 24)
        #expect(inline.alignmentRect.minY > 2)
        #expect(abs(inline.alignmentRect.maxY - inline.size.height) < 0.01)
        #expect(display.alignmentRect.minY == 0)
    }
}

struct YAMLFrontMatterTests {
    @Test func extractsMultilineHeaderAndBody() {
        let raw = "---\ntitle: Example\ntags:\n  - one\n\n# YAML comment\n---\n# Heading\nBody"
        let header = YAMLFrontMatter.extract(from: raw)
        #expect(header?.yaml == "title: Example\ntags:\n  - one\n\n# YAML comment")
        #expect(header?.remainder == "# Heading\nBody")
        #expect(header?.source == "---\ntitle: Example\ntags:\n  - one\n\n# YAML comment\n---")
    }

    @Test func handlesCRLFAndEndMarker() {
        let header = YAMLFrontMatter.extract(from: "---\r\ntitle: Example\r\n...\r\nText")
        #expect(header?.yaml == "title: Example\r")
        #expect(header?.remainder == "Text")
    }

    @Test(arguments: ["---\ntitle: unclosed", "Text\n---\ntitle: example\n---", " ---\na: b\n---"])
    func leavesOtherMarkdownAlone(source: String) {
        #expect(YAMLFrontMatter.extract(from: source) == nil)
    }

    @Test func protectsEmbeddedFences() {
        let header = YAMLFrontMatter.extract(from: "---\nvalue: |\n  ~~~\n---")!
        #expect(header.markdownCodeBlock.hasPrefix("~~~~yaml\n"))
        #expect(header.markdownCodeBlock.hasSuffix("\n~~~~"))
    }
}
