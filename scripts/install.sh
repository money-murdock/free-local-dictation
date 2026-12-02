#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if pgrep -x PersonalDictation >/dev/null; then
    echo 'Quit Personal Dictation from its waveform menu, then rerun this script.' >&2
    exit 1
fi
source_app='dist/Personal Dictation.app'
if [[ ! -d "$source_app" ]]; then
    echo 'Build first with: bash scripts/setup.sh' >&2
    exit 1
fi
codesign --verify --deep --strict "$source_app"
destination="$HOME/Applications/Personal Dictation.app"
mkdir -p "$HOME/Applications"
ditto "$source_app" "$destination"
codesign --verify --deep --strict "$destination"
open "$destination"
echo 'Enable Microphone and Accessibility in the app, then focus a text field and hold Fn.'
