#!/bin/bash
# On one of GitHub's throwaway Macs: lets the freshly built app record the screen, overloads the Mac so that pictures are
# skipped, and keeps the recording in check/. Changes the Mac's privacy settings, so never run it on a real one.
set -uo pipefail
[ "${GITHUB_ACTIONS:-}" = true ] || { echo "Only for GitHub's Macs."; exit 1; }
ID=com.quantisheet.quanticast; APP="$PWD/dist/QuantiClip.app"; SECS=${1:-150}; mkdir -p check
for db in "/Library/Application Support/com.apple.TCC/TCC.db" "$HOME/Library/Application Support/com.apple.TCC/TCC.db"; do for s in ScreenCapture Microphone; do
  sudo sqlite3 "$db" "INSERT OR REPLACE INTO access (service,client,client_type,auth_value,auth_reason,auth_version,indirect_object_identifier,flags,last_modified) VALUES ('kTCCService$s','$ID',0,2,4,1,'UNUSED',0,strftime('%s','now'));" && echo "allowed $s"
done; done; sudo killall tccd 2>/dev/null; sleep 2
"$APP/Contents/MacOS/QuantiClip" --samples "$HOME/Movies/pictures" && cp -R "$HOME/Movies/pictures" check/ || echo "FAILED no pictures"
defaults write $ID Mode Meeting; defaults write $ID Settings.Meeting -data "$(printf '{"quality":2,"fps":30,"sound":true,"mic":true,"pointer":true,"clicks":false,"countdown":false,"source":"display:0"}' | xxd -p | tr -d '\n')"
xcrun swiftc -O Checks/mac/clock.swift -o check/clock && check/clock & sleep 8
open "$APP"; sleep 6; screencapture -x check/before.png
key() { osascript -e "tell application \"System Events\" to keystroke \"$1\" using {control down, shift down}"; }
key r; sleep 6; screencapture -x check/during.png; N=$(sysctl -n hw.ncpu); L=()
for _ in $(seq $((N * 6))); do yes >/dev/null 2>&1 & L+=($!); done
sleep "$SECS"; kill "${L[@]}" 2>/dev/null; sleep 3; key r; sleep 8; screencapture -x check/after.png; killall clock 2>/dev/null; rm -f check/clock
osascript -e 'tell application "QuantiClip" to quit'; sleep 2
find "$HOME/Movies/QuantiClip" -name '*.mp4' -print -exec cp {} check/ \; || echo "FAILED nothing was saved in Movies"
ls -la check; ls check/*.mp4 >/dev/null
