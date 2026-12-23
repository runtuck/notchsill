#!/bin/zsh
# Builds Notchsill.app. Needs the Xcode Command Line Tools.
#
#   ./build.sh            build for this Mac: build/Notchsill.app
#   ./build.sh install    build for this Mac and install to ~/Applications
#   ./build.sh release    universal build (Apple silicon + Intel), no install:
#                         dist/Notchsill-<version>.zip, its .sha256 and .sig
#   ./build.sh test       run the unit tests
#   ./build.sh uitest     a test build that takes commands (tools/uitest), never shipped: build/uitest/Notchsill Test.app
#   ./build.sh snapshot   render the real views with demo data to docs/snapshots (offscreen)
#
# Signed with the self-signed "runtuck Notchsill" certificate when it is on this Mac (tools/make_codesign_identity.sh),
# else ad-hoc. Not notarized.
set -euo pipefail
cd "$(dirname "$0")"

VERSION=1.3.0
BUILD=6
MIN_MACOS=14.0
MODE=${1:-build}
CORE=(Source/Layout.swift Source/Motion.swift Source/Core.swift Source/Moments.swift Source/Store.swift Source/ReleaseCheck.swift)
SOURCES=($CORE Source/NowPlaying.swift Source/Audio.swift Source/Levels.swift Source/CalendarSource.swift Source/Shelf.swift Source/Battery.swift
         Source/Alerts.swift Source/Clips.swift
         Source/Mirror.swift Source/Windows.swift Source/Hotkey.swift Source/Hub.swift Source/Islands.swift Source/Touch.swift Source/Views.swift
         Source/Updater.swift Source/Settings.swift Source/main.swift)
FRAMEWORKS=(-framework AppKit -framework SwiftUI -framework Carbon -framework ServiceManagement -framework CryptoKit
            -framework CoreAudio -framework AudioToolbox -framework AVFoundation -framework EventKit -framework QuickLookThumbnailing
            -framework IOKit -framework QuartzCore)

run_tests() {
    mkdir -p build
    swiftc -swift-version 6 -o build/tests "${CORE[@]}" Tests/main.swift
    ./build/tests
}

compile() { # $1 = arch, $2 = output
    swiftc -swift-version 6 -O -target "$1-apple-macos$MIN_MACOS" -o "$2" "${SOURCES[@]}" "${FRAMEWORKS[@]}"
}

make_app() { # $@ = arches
    local app=build/Notchsill.app
    rm -rf "$app" build/AppIcon.iconset
    mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" build/AppIcon.iconset

    local bins=()
    for arch in "$@"; do
        compile "$arch" "build/Notchsill-$arch"
        bins+=("build/Notchsill-$arch")
    done
    lipo -create "${bins[@]}" -output "$app/Contents/MacOS/Notchsill"

    # App icon from Source/icon.png (regenerate it with: swift tools/make_icon.swift Source/icon.png)
    for s in 16 32 128 256 512; do
        sips -z $s $s Source/icon.png --out build/AppIcon.iconset/icon_${s}x${s}.png >/dev/null
        sips -z $((s*2)) $((s*2)) Source/icon.png --out build/AppIcon.iconset/icon_${s}x${s}@2x.png >/dev/null
    done
    iconutil -c icns build/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"

    cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Notchsill</string>
    <key>CFBundleDisplayName</key><string>Notchsill</string>
    <key>CFBundleIdentifier</key><string>io.github.runtuck.notchsill</string>
    <key>CFBundleExecutable</key><string>Notchsill</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$BUILD</string>
    <key>NSHumanReadableCopyright</key><string>MIT License</string>
    <key>NSCameraUsageDescription</key><string>For the Mirror tab, so you can check how you look before a call. The camera is on only while that tab is open, and nothing is recorded.</string>
    <key>NSCalendarsFullAccessUsageDescription</key><string>To show today’s events and a Join button in the notch. Events are read on your Mac and never saved or sent.</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
    <key>LSMinimumSystemVersion</key><string>$MIN_MACOS</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
    plutil -lint "$app/Contents/Info.plist" >/dev/null

    # Hardened runtime with only the Camera (Mirror) and Calendar entitlements.
    # Signed with the stable runtuck identity when it is on this Mac, so macOS keeps those permissions across versions.
    local ent=Source/Notchsill.entitlements
    local kc="${NOTCHSILL_SIGN_KEYCHAIN:-$HOME/.config/runtuck/notchsill-codesign/signing.keychain-db}"
    local id="${NOTCHSILL_SIGN_IDENTITY:-D2AA0762A797D3057A464B11A8C1A9C783E06FD9}"
    if [[ -f "$kc" && -f "$(dirname "$kc")/keychain.pass" ]]; then
        old=(${(f)"$(security list-keychains -d user | tr -d '"' | sed 's/^ *//')"})
        # Whatever happens (error, Ctrl-C), put the search list back and lock the signing keychain again.
        trap 'security list-keychains -d user -s "${old[@]}"; security lock-keychain "$kc" 2>/dev/null' EXIT
        trap 'security list-keychains -d user -s "${old[@]}"; security lock-keychain "$kc" 2>/dev/null; exit 130' INT TERM
        security unlock-keychain -p "$(cat "$(dirname "$kc")/keychain.pass")" "$kc"
        security list-keychains -d user -s "${old[@]}" "$kc"
        codesign --force --options runtime --entitlements "$ent" --keychain "$kc" --sign "$id" "$app"
        security list-keychains -d user -s "${old[@]}"
        security lock-keychain "$kc"
        trap - EXIT INT TERM
    else
        echo "note: signing ad-hoc (no runtuck signing identity found)"
        codesign --force --options runtime --entitlements "$ent" --sign - "$app"
    fi
    codesign --verify --strict "$app"
}

case "$MODE" in
    test)
        run_tests
        ;;
    uitest)
        # The same app with test commands compiled in (Source/UITest.swift). Never shipped.
        app="build/uitest/Notchsill Test.app"
        mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
        if [ -f build/AppIcon.icns ]; then cp build/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"; fi
        swiftc -swift-version 6 -Onone -D UITEST -target "$(uname -m)-apple-macos$MIN_MACOS" -o "$app/Contents/MacOS/NotchsillTest" \
            "${SOURCES[@]}" Source/UITest.swift "${FRAMEWORKS[@]}"
        cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
    <key>CFBundleName</key><string>Notchsill Test</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleIdentifier</key><string>io.github.runtuck.notchsill.test</string>
    <key>CFBundleExecutable</key><string>NotchsillTest</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>LSUIElement</key><true/>
</dict></plist>
PLIST
        codesign --force --sign - "$app"
        ;;
    release|--release)
        run_tests
        make_app arm64 x86_64
        mkdir -p dist
        zip="dist/Notchsill-$VERSION.zip"
        rm -f "$zip" "$zip.sha256"
        ditto -c -k --keepParent build/Notchsill.app "$zip"
        (cd dist && shasum -a 256 "Notchsill-$VERSION.zip" > "Notchsill-$VERSION.zip.sha256")
        # Sign the hash for the in-app updater (key: $NOTCHSILL_SIGNING_KEY or ~/.config/runtuck/notchsill-signing.key).
        rm -f "$zip.sig"
        if [ -n "${NOTCHSILL_SIGNING_KEY:-}" ] || [ -f ~/.config/runtuck/notchsill-signing.key ]; then
            swift tools/sign_release.swift sign "$zip" "$(cut -d' ' -f1 "$zip.sha256")"
        else
            echo "No signing key: built without $zip.sig (the in-app updater will refuse this release)." >&2
        fi
        lipo -archs build/Notchsill.app/Contents/MacOS/Notchsill
        cat "$zip.sha256"
        ;;
    snapshot)
        # Demo-data renders of the real views for docs and the video. Offscreen; never shipped.
        mkdir -p build
        swiftc -swift-version 6 -D SNAPSHOT -target "$(uname -m)-apple-macos$MIN_MACOS" -o build/notchsill-snapshot \
            "${SOURCES[@]}" Source/Snapshot.swift "${FRAMEWORKS[@]}"
        NOTCHSILL_SNAPSHOT_DIR="${2:-docs/snapshots}" ./build/notchsill-snapshot
        ;;
    build)
        make_app "$(uname -m)"
        echo "Built build/Notchsill.app"
        ;;
    install)
        make_app "$(uname -m)"
        mkdir -p ~/Applications
        rm -rf ~/Applications/Notchsill.app
        cp -R build/Notchsill.app ~/Applications/
        echo "Installed ~/Applications/Notchsill.app"
        ;;
    *)
        echo "usage: ./build.sh [build|install|release|--release|test|uitest|snapshot [dir]]" >&2
        exit 2
        ;;
esac
