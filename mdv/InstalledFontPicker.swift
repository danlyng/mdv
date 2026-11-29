import CoreText
import SwiftUI

struct InstalledReaderFont: Hashable, Identifiable, Sendable {
    let postScriptName: String
    let displayName: String

    var id: String { postScriptName }

    static func availableFonts() -> [Self] {
        let collection = CTFontCollectionCreateFromAvailableFonts(
            [kCTFontCollectionRemoveDuplicatesOption: true] as CFDictionary
        )
        let descriptors = CTFontCollectionCreateMatchingFontDescriptors(collection) as? [CTFontDescriptor] ?? []
        return descriptors.compactMap { descriptor -> Self? in
            guard !Task.isCancelled,
                  let name = CTFontDescriptorCopyAttribute(descriptor, kCTFontNameAttribute) as? String else { return nil }
            let displayName = CTFontDescriptorCopyLocalizedAttribute(descriptor, kCTFontDisplayNameAttribute, nil) as? String
            return Self(postScriptName: name, displayName: displayName ?? name)
        }.sorted {
            let order = $0.displayName.localizedStandardCompare($1.displayName)
            return order == .orderedSame ? $0.postScriptName < $1.postScriptName : order == .orderedAscending
        }
    }

    func matches(_ query: String) -> Bool {
        query.isEmpty || displayName.localizedStandardContains(query) || postScriptName.localizedStandardContains(query)
    }
}

struct InstalledFontPicker: View {
    let onChoose: (InstalledReaderFont) -> Void

    @Environment(\.dismiss) private var dismiss
    @FocusState private var searchFocused: Bool
    @State private var query = ""
    @State private var fonts: [InstalledReaderFont]?
    @State private var visibleFonts: [InstalledReaderFont] = []
    @State private var duplicateNames: Set<String> = []
    @State private var selectedID: String?

    var body: some View {
        let selection = visibleFonts.first { $0.id == selectedID }
        VStack(spacing: 12) {
            TextField("Search fonts", text: $query)
                .textFieldStyle(.roundedBorder)
                .focused($searchFocused)

            fontList.overlay {
                if let fonts {
                    if visibleFonts.isEmpty {
                        Text(fonts.isEmpty ? "No fonts available" : "No matching fonts")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ProgressView("Loading fonts…")
                }
            }

            if let selection {
                Text("The quick brown fox jumps over the lazy dog.")
                    .font(.custom(selection.postScriptName, size: 18))
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, minHeight: 50)
            }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Choose") {
                    if let selection { choose(selection) }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selection == nil)
            }
        }
        .padding(16)
        .frame(width: 440, height: 460)
        .task {
            searchFocused = true
            let load = Task.detached(priority: .userInitiated) { InstalledReaderFont.availableFonts() }
            let loaded = await withTaskCancellationHandler {
                await load.value
            } onCancel: {
                load.cancel()
            }
            guard !Task.isCancelled else { return }
            duplicateNames = Set(Dictionary(grouping: loaded, by: \.displayName).filter { $0.value.count > 1 }.keys)
            fonts = loaded
            updateSearch()
        }
        .onChange(of: query) { _ in updateSearch() }
    }

    private var fontList: some View {
        List(visibleFonts, selection: $selectedID) { font in
            HStack {
                Text(font.displayName)
                if duplicateNames.contains(font.displayName) {
                    Text(font.postScriptName)
                        .foregroundStyle(.secondary)
                }
            }
            .tag(font.id)
        }
        .listStyle(.plain)
    }

    private func updateSearch() {
        guard let fonts else { return }
        let filter = query.trimmingCharacters(in: .whitespacesAndNewlines)
        visibleFonts = filter.isEmpty ? fonts : fonts.filter { $0.matches(filter) }
        if let selectedID, !visibleFonts.contains(where: { $0.id == selectedID }) {
            self.selectedID = nil
        }
    }

    private func choose(_ font: InstalledReaderFont) {
        onChoose(font)
        dismiss()
    }
}
