#!/bin/zsh
set -euo pipefail

ROOT=${0:A:h:h}
CONFIGURATION=${CONFIGURATION:-release}
OUTPUT="$ROOT/build/IconFit for Mac.app"

cd "$ROOT"
swift build -c "$CONFIGURATION"
rm -rf "$OUTPUT"
mkdir -p "$OUTPUT/Contents/MacOS" "$OUTPUT/Contents/Resources"
cp "$ROOT/.build/$CONFIGURATION/IconFitApp" "$OUTPUT/Contents/MacOS/IconFitApp"
cp "$ROOT/Scripts/Info.plist" "$OUTPUT/Contents/Info.plist"
codesign --force --sign - "$OUTPUT"
echo "$OUTPUT"
