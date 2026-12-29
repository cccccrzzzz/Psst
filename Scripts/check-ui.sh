#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
files=()
for source in Sources/Psst/*.swift; do
    if [[ "$source" != "Sources/Psst/Psst.swift" ]]; then files+=("$source"); fi
done
xcrun swiftc -swift-version 6 -target "$(uname -m)-apple-macosx26.0" \
    "${files[@]}" Tools/CheckUI.swift -o .build/PsstUICheck
.build/PsstUICheck "$@"
