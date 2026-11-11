import SwiftUI
import AppKit

struct FolderItem: Identifiable, Equatable, Sendable {
    let url: URL
    let name: String
    let isDirectory: Bool
    var id: URL { url }

    static func isDocument(_ url: URL) -> Bool {
        ["md", "markdown", "mdown", "mkd", "txt"].contains(url.pathExtension.lowercased())
    }

    /// Only read the requested level. Expanding a folder loads its children;
    /// opening a large project never recursively scans the whole repository.
    static func contents(of directory: URL) throws -> [FolderItem] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isPackageKey]
        let urls = try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]
        )
        var items: [FolderItem] = []
        for url in urls {
            try Task.checkCancellation()
            guard let values = try? url.resourceValues(forKeys: keys), values.isPackage != true else { continue }
            let isDirectory = values.isDirectory == true
            guard isDirectory || (values.isRegularFile == true && isDocument(url)) else { continue }
            items.append(FolderItem(url: url.standardizedFileURL, name: url.lastPathComponent, isDirectory: isDirectory))
        }
        return items.sorted {
            if $0.isDirectory != $1.isDirectory { return $0.isDirectory }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }
}

struct FolderBrowserView: View {
    let root: URL?
    let selectedFile: URL?
    let open: (URL) -> Void
    let chooseFolder: () -> Void
    @State private var revision = 0

    private var selection: Binding<URL?> {
        Binding(
            get: { selectedFile },
            set: { url in
                if let url, url != selectedFile { open(url) }
            }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if let root {
                    Label(root.lastPathComponent.isEmpty ? "/" : root.lastPathComponent, systemImage: "folder")
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(root.path)
                    Spacer(minLength: 4)
                    Button {
                        open(root.deletingLastPathComponent())
                    } label: {
                        Image(systemName: "arrow.up")
                    }
                    .disabled(root.path == "/")
                    .help("Open parent folder")
                    Button {
                        revision &+= 1
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .help("Refresh folder")
                } else {
                    Text("Current Folder")
                    Spacer()
                }
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.secondary)
            .buttonStyle(.borderless)
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 6)

            if let root {
                List(selection: selection) {
                    FolderContentsView(root: root, directory: root, revision: revision, open: open)
                }
                .id(root)
                .listStyle(.sidebar)
                .scrollContentBackground(.hidden)
                .accessibilityLabel("Current folder")
            } else {
                VStack(spacing: 8) {
                    Spacer()
                    Text("No folder open")
                        .foregroundStyle(.secondary)
                    Button("Open File or Folder…", action: chooseFolder)
                    Spacer()
                }
                .font(.system(size: 12))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            revision &+= 1
        }
    }
}

private struct FolderContentsView: View {
    let root: URL
    let directory: URL
    let revision: Int
    let open: (URL) -> Void
    @State private var items: [FolderItem] = []
    @State private var loading = true
    @State private var error: String?

    var body: some View {
        Group {
            if loading && items.isEmpty {
                Text("Loading…").foregroundStyle(.secondary)
            } else if let error {
                Text(error).foregroundStyle(.secondary)
            } else if items.isEmpty {
                Text("No Markdown or text files").foregroundStyle(.secondary)
            } else {
                ForEach(items) { item in
                    if item.isDirectory {
                        FolderBranchView(root: root, item: item, revision: revision, open: open)
                    } else {
                        Label(item.name, systemImage: "doc.text")
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .tag(item.url)
                            .help(item.url.path)
                            .contextMenu {
                                CopyPathMenuItems(url: item.url, relativeTo: root)
                                Button("Reveal in Finder") {
                                    NSWorkspace.shared.activateFileViewerSelecting([item.url])
                                }
                            }
                    }
                }
            }
        }
        .task(id: revision) {
            loading = true
            let worker = Task.detached(priority: .userInitiated) {
                try FolderItem.contents(of: directory)
            }
            do {
                let result = try await withTaskCancellationHandler {
                    try await worker.value
                } onCancel: {
                    worker.cancel()
                }
                guard !Task.isCancelled else { return }
                if result != items { items = result }
                error = nil
            } catch {
                guard !Task.isCancelled else { return }
                self.error = "Unable to read this folder"
            }
            loading = false
        }
    }
}

private struct FolderBranchView: View {
    let root: URL
    let item: FolderItem
    let revision: Int
    let open: (URL) -> Void
    @State private var expanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            if expanded {
                // Type erasure terminates the recursive view type. State and
                // directory work live only as long as this branch is expanded.
                AnyView(FolderContentsView(root: root, directory: item.url, revision: revision, open: open))
            }
        } label: {
            Label(item.name, systemImage: "folder")
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { open(item.url) }
                .help(item.url.path)
                .contextMenu {
                    Button("Open Folder") { open(item.url) }
                    CopyPathMenuItems(url: item.url, relativeTo: root)
                    Button("Reveal in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([item.url])
                    }
                }
        }
    }
}
