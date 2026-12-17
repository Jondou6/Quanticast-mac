#!/bin/bash
# Tests the Safari extension in Apple's web engine, without Safari itself.
set -euo pipefail
cd "$(dirname "$0")"; T=$(mktemp -d)
xcrun swiftc -swift-version 5 -parse-as-library -typecheck -application-extension ../../Support/Safari/Handler.swift
xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macos15.4" main.swift ../../Support/Safari/Handler.swift -o "$T/check"
python3 -m http.server 8124 --bind 127.0.0.1 --directory "$PWD" >/dev/null 2>&1 & S=$!; trap 'kill $S' EXIT; sleep 1
"$T/check" "$(cd ../../Support/Safari/Resources && pwd)" || { c=$?; sleep 6; for f in ~/Library/Logs/DiagnosticReports/check*; do [ -f "$f" ] && python3 - "$f" <<'PY'
import json,sys
t=open(sys.argv[1]).read();d=json.loads(t[t.index('\n')+1:]);print('FAILED crash',d.get('exception'),d.get('asi'))
for x in d['threads']:
    if x.get('triggered'):
        for f in x['frames'][:14]: print('FAILED  at',f.get('symbol'),f.get('sourceFile',''),f.get('sourceLine',''))
PY
done; exit $c; }
