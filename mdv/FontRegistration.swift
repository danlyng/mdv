import Foundation
import AppKit
import CoreText

/// Bundled fonts registered into the process-local font space at app launch.
/// We don't install fonts on the user's system — these live in
/// `mdv.app/Contents/Resources/` and disappear when the app exits.
enum FontRegistration {
    /// File names and formats of the bundled fonts.
    /// Alegreya: six weights for reader font selection.
    /// OpenDyslexic: four weights for the Dyslexia appearance — the FOSS face
    /// purpose-built for dyslexic readability (weighted glyph bottoms).
    /// Besley: six weights for the Solarium reading appearance — Owen Earl's
    /// slab-serif revival (Indestructible Type, OFL), tuned for sustained
    /// screen reading.
    /// Atkinson Hyperlegible Next + Mono: one variable TTF apiece for Legible.
    private static let bundledFonts = [
        ("Alegreya-Regular", "otf"),
        ("Alegreya-Italic", "otf"),
        ("Alegreya-Medium", "otf"),
        ("Alegreya-Bold", "otf"),
        ("Alegreya-BoldItalic", "otf"),
        ("Alegreya-ExtraBold", "otf"),
        ("OpenDyslexic-Regular", "otf"),
        ("OpenDyslexic-Italic", "otf"),
        ("OpenDyslexic-Bold", "otf"),
        ("OpenDyslexic-Bold-Italic", "otf"),
        ("Besley-Regular", "otf"),
        ("Besley-Italic", "otf"),
        ("Besley-SemiBold", "otf"),
        ("Besley-SemiBoldItalic", "otf"),
        ("Besley-Bold", "otf"),
        ("Besley-BoldItalic", "otf"),
        ("AtkinsonHyperlegibleNextVF-Variable", "ttf"),
        ("AtkinsonHyperlegibleMonoVF-Variable", "ttf"),
    ]

    static func registerBundledFonts() {
        for (name, fileExtension) in bundledFonts {
            guard let url = Bundle.main.url(forResource: name, withExtension: fileExtension) else {
                NSLog("[mdv] missing bundled font: \(name).\(fileExtension)")
                continue
            }
            var error: Unmanaged<CFError>?
            let ok = CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error)
            if !ok, let e = error?.takeRetainedValue() {
                // Already-registered errors are benign on relaunch in the same
                // session; log and move on.
                NSLog("[mdv] register \(name): \(e)")
            }
        }

        // Resolve the Dyslexia appearance' body family while we're already in App.init
        // on the main thread, AppKit is up, and the bundled OpenDyslexic has just
        // been registered. Doing this here (instead of from a `static let` lazy
        // initializer that fires on first ReaderStyle access) was a stability fix:
        // on macOS 14.4 the lazy-static-let path triggered a Swift runtime
        // EXC_BREAKPOINT inside AppearancePreferences.init when ReaderStyle.standardErin
        // was constructed for the first time. Resolving up-front avoids that.
        let families = NSFontManager.shared.availableFontFamilies
        for candidate in ["Dyslexie", "Dyslexie LT", "Dyslexie Regular"] {
            if families.contains(candidate) {
                dyslexiaBodyFamily = candidate
                return
            }
        }
        // Fallback already in place from the property's default value.
    }

    /// Family name to use for the Standard Erin appearance' body text. Prefers
    /// Dyslexie (Christian Boer's commercial face) when the user has it
    /// installed system-wide via Font Book; falls back to bundled OpenDyslexic.
    /// Both faces share the weighted-bottom design and have effectively the
    /// same measure and cap height, so the rest of the typography works for either.
    /// Set in `registerBundledFonts()` — App.init calls that before any
    /// ReaderStyle accesses this, so before the reader style constructs the value
    /// is final.
    static private(set) var dyslexiaBodyFamily: String = "OpenDyslexic"

    /// Regular named instances embedded in the variable TTFs. The files'
    /// default instances are Light, so using only the family name would make
    /// unweighted SwiftUI text resolve to 300 instead of the intended 400.
    static let legibleBodyFontName = "AtkinsonHyperlegibleNextVFLight-Regular"
    static let legibleMonoFontName = "AtkinsonHyperlegibleMonoVFLight-Regular"

    /// Whether the resolved family is the user's system-installed Dyslexie
    /// rather than the bundled OpenDyslexic. Surfaced for menu help text.
    static var dyslexiaUsingDyslexie: Bool {
        dyslexiaBodyFamily != "OpenDyslexic"
    }
}
