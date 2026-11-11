import AppKit
import SwiftUI

struct CopyPathMenuItems: View {
    let url: URL
    let relativeTo: URL?

    var body: some View {
        Button {
            copy(url.path)
        } label: {
            Label("Copy Path", systemImage: "doc.on.doc")
        }
        Button {
            copy(Self.relativePath(to: url, from: relativeTo ?? url.deletingLastPathComponent()))
        } label: {
            Label("Copy Relative Path", systemImage: "doc.on.doc")
        }
    }

    /// Compute paths lexically without reading the filesystem or resolving symlinks.
    static func relativePath(to target: URL, from base: URL) -> String {
        let targetParts = target.standardizedFileURL.pathComponents
        let baseParts = base.standardizedFileURL.pathComponents
        let sharedCount = zip(targetParts, baseParts).prefix { $0 == $1 }.count
        let parts = Array(repeating: "..", count: baseParts.count - sharedCount)
            + targetParts.dropFirst(sharedCount)
        return parts.isEmpty ? "." : parts.joined(separator: "/")
    }

    private func copy(_ path: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(path, forType: .string)
    }
}
