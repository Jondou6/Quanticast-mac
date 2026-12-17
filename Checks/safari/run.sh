#!/bin/bash
# Tests the Safari extension in Apple's web engine, without Safari itself.
set -euo pipefail
cd "$(dirname "$0")"; T=$(mktemp -d)
xcrun swiftc -swift-version 5 -parse-as-library -typecheck -application-extension ../../Support/Safari/Handler.swift
xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macos15.4" main.swift ../../Support/Safari/Handler.swift -o "$T/check"
python3 -m http.server 8124 --bind 127.0.0.1 --directory "$PWD" >/dev/null 2>&1 & S=$!; trap 'kill $S' EXIT; sleep 1
"$T/check" ../../Support/Safari/Resources
