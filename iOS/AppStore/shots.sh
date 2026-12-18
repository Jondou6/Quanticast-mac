#!/bin/bash
# Makes the App Store screenshots: runs the tour on a 6.9" iPhone and a 13" iPad simulator with made-up
# content and a clean status bar, and keeps pictures 1, 2, 5 and 7 in iOS/AppStore/screens/{iphone,ipad}.
set -euo pipefail
cd "$(dirname "$0")/.."
command -v xcodegen >/dev/null || brew install -q xcodegen; xcodegen -q
pick() { xcrun simctl list devices available -j | python3 -c "
import json,sys; d=json.load(sys.stdin)['devices']
# Runtime ids look like com.apple.CoreSimulator.SimRuntime.iOS-27-0; skip any other key that merely contains 'iOS'
# (for example one ending in 'iPhone19'), which crashed with: ValueError: invalid literal for int() ... 'iPhone19'.
import re
def ver(k): return tuple(int(x) for x in re.findall(r'\d+', k.split('SimRuntime.iOS-', 1)[1]))
rs=sorted([k for k in d if 'SimRuntime.iOS-' in k and re.match(r'\d', k.split('SimRuntime.iOS-', 1)[1])], key=ver, reverse=True)
for pre in sys.argv[1:]:
  for k in rs:
    for x in d[k]:
      if x['name'].startswith(pre): print(x['udid'], x['name'].replace(' ','_')); sys.exit()
sys.exit('no simulator for '+' or '.join(sys.argv[1:]))" "$@"; }
read P PN <<<"$(pick 'iPhone 17 Pro Max' 'iPhone 16 Pro Max' 'iPhone 18 Pro Max')"; read T TN <<<"$(pick 'iPad Pro 13-inch' 'iPad Pro (13-inch)')"
echo "iPhone: $PN  iPad: $TN"
D=$(mktemp -d)
# Signed ad hoc (not unsigned) so the app keeps its app group: without it the sample recording is moved onto itself and shows as "Recording sample (2) (2)".
xcodebuild build-for-testing -project QuantiCast.xcodeproj -scheme QuantiCast -destination "id=$P" -derivedDataPath "$D" CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO > shots-build.log 2>&1 || { grep -E "error:" shots-build.log | sort -u | head -20; exit 1; }
RUN=$(ls "$D"/Build/Products/*.xctestrun | head -1); echo "test run file: $RUN"
rm -rf AppStore/screens AppStore/tour; mkdir -p AppStore/screens/iphone AppStore/screens/ipad
for pair in "$P iphone" "$T ipad"; do set -- $pair; U=$1; K=$2
  # One simulator at a time, and the app installed up front, so a failed install shows its real reason (xcodebuild only said
  # "The bundle identifier for QuantiCast couldn't be read" on the iPad).
  xcrun simctl shutdown all 2>/dev/null || true
  xcrun simctl boot "$U" 2>/dev/null || true; xcrun simctl bootstatus "$U" -b >/dev/null
  xcrun simctl install "$U" "$D/Build/Products/Debug-iphonesimulator/QuantiCast.app" || echo "::warning::$K: installing the app on the simulator failed"
  # The tour taps Save to Photos; without this grant the permission alert blocks the tour (Sample button, guide steps) and only "1 record" is captured.
  xcrun simctl privacy "$U" grant photos-add com.quantisheet.quanticast || true
  xcrun simctl status_bar "$U" override --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100
  xcrun simctl ui "$U" appearance light || true
  # Up to 3 tries. A retry runs only the tests that failed (a simulator can time out launching the app), and keeps the pictures from every try.
  only=(); outs=(); : > "shots-$K.log"
  for n in 1 2 3; do
    xcodebuild test-without-building -xctestrun "$RUN" -destination "id=$U" -resultBundlePath "$D/$K-$n.xcresult" ${only[@]+"${only[@]}"} > "shots-$K-$n.log" 2>&1 && rc=0 || rc=$?
    cat "shots-$K-$n.log" >> "shots-$K.log"
    out="$D/att-$K-$n"; xcrun xcresulttool export attachments --path "$D/$K-$n.xcresult" --output-path "$out" >/dev/null 2>&1 && outs+=("$out")
    [ $rc = 0 ] && break
    grep -E "error: -|Test Case.*failed" "shots-$K-$n.log" | tr -d '\r' | cut -c1-900 | sed "s/^/::warning::$K try $n: /" || true
    failed=$(grep -oE "Test Case '-\[UITests\.Tour test[A-Za-z]+\]' failed" "shots-$K-$n.log" | grep -oE "test[A-Za-z]+" | sort -u || true)
    only=(); for t in $failed; do only+=("-only-testing:UITests/Tour/$t"); done
    sleep 5; done
  [ $rc = 0 ] || echo "::warning::The $K tour did not pass fully after $n tries; using the pictures it took"
  # Every picture the tour took (and what was on screen when something was missing), kept for the run's "tour" download.
  mkdir -p "AppStore/tour/$K"; for o in ${outs[@]+"${outs[@]}"}; do cp -R "$o" "AppStore/tour/$K/" 2>/dev/null || true; done; cp "shots-$K.log" AppStore/tour/ 2>/dev/null || true
  python3 - "AppStore/screens/$K" ${outs[@]+"${outs[@]}"} <<'PY'
import json, sys, shutil, pathlib
dst, srcs = pathlib.Path(sys.argv[1]), [pathlib.Path(a) for a in sys.argv[2:]]
want = {"1 record": "1-record", "2 player": "2-trim", "5 markup": "3-markup", "7 guide": "4-guide"}
found = {}
for src in srcs:
  if not (src / "manifest.json").exists(): continue
  for t in json.load(open(src / "manifest.json")):
    for a in t.get("attachments", []):
        name = a.get("suggestedHumanReadableName", "")
        for k, v in want.items():
            if name.startswith(k + "_") or name.startswith(k + ".") or name == k: found[v] = src / a["exportedFileName"]
for v, f in sorted(found.items()): shutil.copy(f, dst / f"{v}.png")
missing = sorted(set(want.values()) - set(found)); print("missing:", missing) if missing else None
PY
  for f in AppStore/screens/$K/*.png; do echo "$f $(sips -g pixelWidth -g pixelHeight "$f" | awk '/pixel/{printf $2" "}')"; done
done
n1=$(ls AppStore/screens/iphone | wc -l); n2=$(ls AppStore/screens/ipad | wc -l); echo "iPhone $n1, iPad $n2 pictures"; [ "$n1" -ge 4 ] && [ "$n2" -ge 4 ]
