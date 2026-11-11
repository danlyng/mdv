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
}
