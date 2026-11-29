set shell := ["bash", "-euo", "pipefail", "-c"]

app := "build/mdv.app"
installed_app := "/Applications/mdv.app"
lsregister := "/System/Library/Frameworks/CoreServices.framework/Versions/Current/Frameworks/LaunchServices.framework/Versions/Current/Support/lsregister"

# Build and package a local app bundle (release by default; accepts debug).
[positional-arguments]
build config="release":
    #!/usr/bin/env bash
    set -euo pipefail

    CONFIG="$1"
    case "$CONFIG" in
      debug|release) ;;
      *) echo "usage: just build [debug|release]"; exit 1 ;;
    esac

    echo "→ swift build -c $CONFIG"
    swift build -c "$CONFIG"

    BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"
    # SwiftPM's executable accessor uses the bundle root. Signed macOS apps
    # keep resources under Contents/Resources; adjust generated code, then rebuild.
    ACCESSOR="$BIN_DIR/SwiftMath.build/DerivedSources/resource_bundle_accessor.swift"
    if [ -f "$ACCESSOR" ] && grep -q 'Bundle.main.bundleURL' "$ACCESSOR"; then
        perl -pi -e 's/Bundle\.main\.bundleURL/Bundle.main.resourceURL!/g' "$ACCESSOR"
        swift build -c "$CONFIG"
    fi
    BIN="$BIN_DIR/mdv"
    [ -x "$BIN" ] || { echo "✗ binary missing at $BIN"; exit 1; }

    APP="{{app}}"
    echo "→ assembling $APP"
    rm -rf "$APP"
    mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

    cp "$BIN"                       "$APP/Contents/MacOS/mdv"
    cp mdv/Info.plist               "$APP/Contents/Info.plist"
    cp mdv/AppIcon.icns             "$APP/Contents/Resources/AppIcon.icns"
    cp mdv/Fonts/*.otf              "$APP/Contents/Resources/"
    cp mdv/Fonts/*.ttf              "$APP/Contents/Resources/"
    cp mdv/Fonts/*.txt              "$APP/Contents/Resources/"
    cp mdv/Grammars/*-highlights.scm "$APP/Contents/Resources/"

    # SwiftPM resource bundles include the math fonts and their licenses.
    for bundle in "$BIN_DIR"/*.bundle; do
        [ ! -d "$bundle" ] || cp -R "$bundle" "$APP/Contents/Resources/"
    done

    # Bundle the CLI helper so the app can install /usr/local/bin/mdv pointing
    # at this script — the in-app "Install Command Line Tool…" menu symlinks
    # to this path.
    cp bin/mdv                       "$APP/Contents/Resources/mdv"
    chmod +x                         "$APP/Contents/Resources/mdv"

    # Bundle the in-app help doc; HelpManager copies it out to a stable path
    # under ~/Library/Application Support/mdv on demand so bookmarks survive.
    cp mdv/Help.md                   "$APP/Contents/Resources/Help.md"

    echo "→ codesigning (adhoc)"
    codesign --force --sign - --entitlements mdv/mdv.entitlements "$APP"

    echo "✓ $APP"

# Prepare the CLI and registration, then replace the installed app bundle last.
install: build
    test -d "{{app}}"
    make --no-print-directory install-cli
    "{{lsregister}}" -f "{{app}}"
    rm -rf "{{installed_app}}"
    cp -R "{{app}}" "{{installed_app}}"

# Build and open the local app bundle for development.
dev: (build "debug")
    open "{{app}}"
