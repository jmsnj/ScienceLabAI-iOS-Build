#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="${1:-$(mktemp -d)}"
mkdir -p "$tmp"
echo "Derived data: $tmp"
python3 Scripts/validate.py
node Tests/studio.cjs
python3 Scripts/check_deployment.py -project ScienceLabAI.xcodeproj -scheme ScienceLabAI
xcrun swiftc Core/Models.swift Core/Database.swift AI/Context.swift Tests/main.swift -lsqlite3 -o "$tmp/core-tests"
"$tmp/core-tests"
xcodebuild -quiet -project ScienceLabAI.xcodeproj -scheme ScienceLabAI -configuration Debug -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' -derivedDataPath "$tmp" CODE_SIGNING_ALLOWED=NO build
xcodebuild -quiet -project ScienceLabAI.xcodeproj -scheme ScienceLabAI -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath "$tmp" CODE_SIGNING_ALLOWED=NO build
for plist in "$tmp"/Build/Products/{Debug-iphonesimulator,Release-iphoneos}/ScienceLabAI.app/Info.plist; do
    app="$(dirname "$plist")"
    test -x "$app/ScienceLabAI"
    test -s "$app/LabContent/Bridge.js"
    test -s "$app/LabContent/Knowledge/library.json"
    test -s "$app/LabContent/Simulations/ohms-law/index.html"
    test "$(/usr/libexec/PlistBuddy -c 'Print :MinimumOSVersion' "$plist")" = "16.0"
done
