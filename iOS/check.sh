#!/bin/bash
# Builds for the simulator and runs the tour on an iPhone and an iPad.
set -uo pipefail
cd "$(dirname "$0")"; command -v xcodegen >/dev/null || brew install -q xcodegen; xcodegen -q || exit 1
D=$(mktemp -d); id() { xcrun simctl list devices available -j | python3 -c "import json,sys;d=json.load(sys.stdin)['devices'];r=sorted([k for k in d if 'iOS-18' in k or 'iOS-26' in k or 'iOS-27' in k],key=lambda k:[int(x) for x in k.split('iOS-')[1].split('-')]);print(next(x['udid'] for k in reversed(r) for x in d[k] if x['name'].startswith('$1') and 'mini' not in x['name']))"; }
P=$(id "iPhone 16"); T=$(id "iPad Pro 11"); echo "devices $P $T"
xcodebuild build-for-testing -project QuantiCast.xcodeproj -scheme QuantiCast -destination "id=$P" -derivedDataPath "$D" CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO > build.log 2>&1 || { grep -E "error:" build.log | sort -u | head -40; tail -5 build.log; exit 1; }
grep -E "warning: " build.log | grep -v "appintents\|metadata" | sed 's/.*iOS\//iOS\//' | sort -u | head; A="$D/Build/Products/Debug-iphonesimulator/QuantiCast.app"; echo "ok     builds"; xcodebuild build -project QuantiCast.xcodeproj -scheme QuantiCast -configuration Release -destination "generic/platform=iOS" -derivedDataPath "$D-r" CODE_SIGNING_ALLOWED=NO > release.log 2>&1 && echo "ok     builds for real devices" || { grep -E "error:" release.log | sort -u | head; exit 1; }; ls "$A/PlugIns"; ls "$A/PlugIns/QuantiCast Safari.appex" | tr '\n' ' '; echo
R=0; mkdir -p pictures; for d in $P $T; do W=iPad; [ "$d" = "$P" ] && W=iPhone
  xcrun simctl boot "$d" 2>/dev/null; xcrun simctl privacy "$d" grant photos-add com.quantisheet.quanticast || true
  for n in 1 2 3; do xcodebuild test-without-building -project QuantiCast.xcodeproj -scheme QuantiCast -destination "id=$d" -derivedDataPath "$D" -resultBundlePath "$D/$d-$n.xcresult" > test.log 2>&1; C=$?; grep -q "Test Case" test.log && break; echo "   $W didn't start, trying again"; sleep 5; done; [ $C = 0 ] || R=1
  grep -E "Test Case.*(passed|failed)|error: -|XCTAssert|sample recording" test.log | sort -u | cut -c1-420 | sed "s/^/$W /"; grep -q "Test Case" test.log || { echo "FAILED $W never started:"; grep -vE "^\s*$" test.log | tail -12 | cut -c1-400 | sed "s/^/FAILED   /"; }; xcrun xcresulttool export attachments --path "$D/$d-$n.xcresult" --output-path "pictures/$d" >/dev/null 2>&1; done
[ $R = 0 ] && echo "All good on iPhone and iPad."; exit $R
