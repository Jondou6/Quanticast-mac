#!/bin/bash
# Turns dist/QuantiClip.app into dist/QuantiClip.pkg, signed for the Mac App Store. Needs the keychain and profiles
# from asc_sign_mac.py, and APPLE_TEAM_ID.
set -euo pipefail
S="$RUNNER_TEMP/signing-mac"; APP=dist/QuantiClip.app; EXT="$APP/Contents/PlugIns/QuantiCast Safari.appex"; ID=com.quantisheet.quanticast
APPCERT=$(security find-identity -v -p codesigning "$KEYCHAIN" | grep "Apple Distribution" | head -1 | awk '{print $2}')
PKGCERT=$(security find-identity -v "$KEYCHAIN" | grep -E "Mac Developer Installer|Mac Installer Distribution" | head -1 | awk '{print $2}')
[ -n "$APPCERT" ] && [ -n "$PKGCERT" ] || { echo "::error::A signing certificate is missing"; security find-identity -v "$KEYCHAIN"; exit 1; }
sign() { # bundle, bundle id, entitlements
  local e="$RUNNER_TEMP/$2.entitlements"; cp "$3" "$e"
  /usr/libexec/PlistBuddy -c "Add :com.apple.application-identifier string $APPLE_TEAM_ID.$2" -c "Add :com.apple.developer.team-identifier string $APPLE_TEAM_ID" "$e"
  cp "$S/$2.provisionprofile" "$1/Contents/embedded.provisionprofile"
  # What Xcode notes about the tools used; the store expects it
  local p="$1/Contents/Info.plist" sdk=$(xcrun --sdk macosx --show-sdk-version) sdkb=$(xcrun --sdk macosx --show-sdk-build-version) xc=$(xcodebuild -version | awk '/^Xcode/{split($2,v,"."); printf "%02d%d%d", v[1], v[2], v[3]}') xb=$(xcodebuild -version | awk '/Build/{print $3}')
  for kv in "DTPlatformName macosx" "DTPlatformVersion $sdk" "DTSDKName macosx$sdk" "DTSDKBuild $sdkb" "DTXcode $xc" "DTXcodeBuild $xb" "BuildMachineOSBuild $(sw_vers -buildVersion)"; do plutil -replace ${kv% *} -string "${kv#* }" "$p"; done
  chmod -R a+rX "$1" # every account on the Mac has to be able to read the app
  xattr -cr "$1"; codesign --force --timestamp --options runtime --entitlements "$e" --sign "$APPCERT" "$1"
}
sign "$EXT" $ID.safari Support/Safari/Safari-mac.entitlements
sign "$APP" $ID Support/QuantiCast.entitlements
codesign --verify --deep --strict --verbose=2 "$APP"
for b in "$APP" "$EXT"; do codesign -dvv "$b" 2>&1 | grep -E "^(Identifier|Authority=Apple Dist|TeamIdentifier)" | sed 's/Authority=.*/signed for distribution/'; codesign -d --entitlements - --xml "$b" 2>/dev/null | plutil -p - | grep -c '"com.apple.security.app-sandbox" => \(1\|true\)' >/dev/null || { echo "::error::$b is not sandboxed"; exit 1; }; done
productbuild --component "$APP" /Applications --sign "$PKGCERT" --keychain "$KEYCHAIN" dist/QuantiClip.pkg
pkgutil --check-signature dist/QuantiClip.pkg | head -4
echo "Version $(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist"), build $(plutil -extract CFBundleVersion raw "$APP/Contents/Info.plist")"
