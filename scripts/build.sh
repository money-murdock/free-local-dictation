#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
test -f models/ggml-small.en.bin || { echo 'Missing models/ggml-small.en.bin; see README.md' >&2; exit 1; }
swift build -c release --product PersonalDictation --scratch-path .build
app='dist/Personal Dictation.app'
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/release/PersonalDictation "$app/Contents/MacOS/PersonalDictation"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp -c models/ggml-small.en.bin "$app/Contents/Resources/ggml-small.en.bin" || cp models/ggml-small.en.bin "$app/Contents/Resources/ggml-small.en.bin"
codesign --force --sign - --identifier com.murdockops.personaldictation "$app"
echo "Built $PWD/$app"
