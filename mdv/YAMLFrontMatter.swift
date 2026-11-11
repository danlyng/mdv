import Foundation

/// A YAML header is recognized only at the start of a document and only when
/// a closing delimiter is present. Keep its source intact for search and copy.
struct YAMLFrontMatter {
    let source: String
    let yaml: String
    let remainder: String

    static func extract(from raw: String) -> YAMLFrontMatter? {
        let lines = raw.components(separatedBy: "\n")
        func normalized(_ line: String) -> String {
            line.hasSuffix("\r") ? String(line.dropLast()) : line
        }
        guard lines.count >= 2, normalized(lines[0]) == "---" else { return nil }
        guard let end = (1..<lines.count).first(where: {
            let line = normalized(lines[$0])
            return line == "---" || line == "..."
        }) else { return nil }
        return YAMLFrontMatter(
            source: lines[0...end].joined(separator: "\n"),
            yaml: lines[1..<end].joined(separator: "\n"),
            remainder: lines.dropFirst(end + 1).joined(separator: "\n")
        )
    }

    var markdownCodeBlock: String {
        // A longer fence cannot be closed by a run occurring in the YAML.
        let longest = yaml.components(separatedBy: "\n")
            .map { $0.drop(while: { $0 == " " }).prefix(while: { $0 == "~" }).count }
            .max() ?? 0
        let fence = String(repeating: "~", count: max(3, longest + 1))
        return "\(fence)yaml\n\(yaml)\n\(fence)"
    }
}
