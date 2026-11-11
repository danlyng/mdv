import Foundation

/// Protect math before Markdown and smart punctuation interpret LaTeX syntax.
enum MathMarkdown {
    struct Expression {
        let range: NSRange
        let latex: String
        let display: Bool
    }

    // Earlier alternatives consume literal Markdown contexts before math is considered.
    private static let tokens = try! NSRegularExpression(pattern: #"(?m)^[ ]{0,3}(`{3,}|~{3,})[^\n]*\n[\s\S]*?(?:^[ ]{0,3}\1[^\n]*(?:\n|$)|\z)|^(?: {4}|\t)[^\n]*(?:\n|$)|(`+)[^`]*(?:`(?!\2)[^`]*)*?\2|\\[\s\S]|\]\([^\n]*?\)|<[^>\n]*>|(?<!\$)\$\$(?!\$)(?<display>(?:\\[\s\S]|[^\\$]|\$(?!\$))+?)\$\$(?!\$)|(?<!\$)\$(?![\s$])(?<inline>(?:\\[^\n]|[^\\$\n])+?)(?<!\s)\$(?![\d$])"#)

    static func expressions(in source: String) -> [Expression] {
        let ns = source as NSString
        return tokens.matches(in: source, range: NSRange(location: 0, length: ns.length)).compactMap { match in
            let display = match.range(withName: "display")
            let inline = match.range(withName: "inline")
            let range = display.location != NSNotFound ? display : inline
            guard range.location != NSNotFound else { return nil }
            return Expression(range: match.range, latex: ns.substring(with: range), display: display.location != NSNotFound)
        }
    }

    static func replacingMath(in source: String) -> String {
        let result = NSMutableString(string: source)
        for expression in expressions(in: source).reversed() {
            let encoded = Data(expression.latex.utf8).base64EncodedString()
            let mode = expression.display ? "display" : "inline"
            // Alt text preserves the source when an image has not loaded yet.
            let alt = expression.latex.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "[", with: "\\[").replacingOccurrences(of: "]", with: "\\]")
                .replacingOccurrences(of: "\n", with: " ")
            let image = "![\(alt)](mdv-math://\(mode)/\(encoded))"
            result.replaceCharacters(in: expression.range, with: expression.display ? "\n\n\(image)\n\n" : image)
        }
        return result as String
    }

    static func decode(_ url: URL) -> (latex: String, display: Bool)? {
        guard url.scheme == "mdv-math", let data = Data(base64Encoded: String(url.path.dropFirst())),
              let latex = String(data: data, encoding: .utf8) else { return nil }
        return (latex, url.host == "display")
    }
}
