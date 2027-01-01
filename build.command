#!/bin/bash
# Builds QuantiCast.app and a .dmg. Double-click it, or run ./build.command
# To sign for other Macs: SIGN="Developer ID Application: Your Name (TEAMID)" ./build.command
set -euo pipefail
cd "$(dirname "$0")"
if ! xcrun --find swift >/dev/null 2>&1; then echo "Apple's developer tools are needed. Run: xcode-select --install"; exit 1; fi
LOG=build.log; : > "$LOG"
if [ -z "${SKIP_CHECKS:-}" ]; then echo "Checking the shared parts…"; swift run -c release coretest 2>&1 | tee -a "$LOG" | tail -1
swift run mactest 2>&1 | tee -a "$LOG" | grep -E "^ok|FAILED|failed|error:|All good|^note"; fi
ARCH=(--arch arm64 --arch x86_64); swift build -c release "${ARCH[@]}" --product QuantiCast >>"$LOG" 2>&1 || { echo "Building for both kinds of Mac didn't work; trying this Mac only."; ARCH=(); swift build -c release --product QuantiCast 2>&1 | tee -a "$LOG" | grep -E "error:" | head -40 || true; }
BIN="$(swift build -c release ${ARCH[@]+"${ARCH[@]}"} --show-bin-path)/QuantiCast"
[ -x "$BIN" ] || { echo; echo "The build stopped. Please send back the file build.log."; exit 1; }
APP=dist/QuantiClip.app; rm -rf dist; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" dist/icon.iconset
cp "$BIN" "$APP/Contents/MacOS/QuantiClip"; cp Support/Info.plist "$APP/Contents/"
for s in 16 32 128 256 512; do sips -z $s $s Support/icon.png --out dist/icon.iconset/icon_${s}x${s}.png >/dev/null; sips -z $((s*2)) $((s*2)) Support/icon.png --out dist/icon.iconset/icon_${s}x${s}@2x.png >/dev/null; done
iconutil -c icns dist/icon.iconset -o "$APP/Contents/Resources/QuantiCast.icns"; rm -rf dist/icon.iconset
# The Safari extension lives inside the app
EXT="$APP/Contents/PlugIns/QuantiCast Safari.appex"; mkdir -p "$EXT/Contents/MacOS" "$EXT/Contents/Resources" .build/safari; PARTS=()
for a in $( [ ${#ARCH[@]} -gt 0 ] && echo arm64 x86_64 || uname -m ); do xcrun swiftc -O -swift-version 5 -parse-as-library -application-extension -module-name QuantiCastSafari -target $a-apple-macos14.0 Support/Safari/Handler.swift -Xlinker -e -Xlinker _NSExtensionMain -o .build/safari/$a 2>&1 | tee -a "$LOG" | grep -E "error:" || true; PARTS+=(.build/safari/$a); done
lipo -create "${PARTS[@]}" -output "$EXT/Contents/MacOS/QuantiCast Safari"; cp Support/Safari/Info-mac.plist "$EXT/Contents/Info.plist"; cp -R Support/Safari/Resources/ "$EXT/Contents/Resources/"
TS=(); [ -n "${SIGN:-}" ] && TS=(--timestamp)  # notarization needs a secure timestamp
codesign --force --options runtime ${TS[@]+"${TS[@]}"} --entitlements Support/Safari/Safari-mac.entitlements --sign "${SIGN:--}" "$EXT"
codesign --force --options runtime ${TS[@]+"${TS[@]}"} --entitlements Support/QuantiCast.entitlements --sign "${SIGN:--}" "$APP"
mkdir dist/dmg; cp -R "$APP" dist/dmg/; ln -s /Applications dist/dmg/Applications; hdiutil create -quiet -volname QuantiClip -srcfolder dist/dmg -format UDZO dist/QuantiClip.dmg; rm -rf dist/dmg
echo; echo "Done: dist/QuantiClip.dmg"; open dist 2>/dev/null || true
