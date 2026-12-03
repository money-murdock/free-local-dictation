#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if pgrep -x PersonalDictation >/dev/null; then
    echo 'Quit Personal Dictation from its waveform menu, then rerun this script.' >&2
    exit 1
else
    process_status=$?
    if [[ "$process_status" != 1 ]]; then
        echo 'Could not check running processes; installation stopped without replacing the app.' >&2
        exit 1
    fi
fi
source_app='dist/Personal Dictation.app'
if [[ ! -d "$source_app" ]]; then
    echo 'Build first with: bash scripts/setup.sh' >&2
    exit 1
fi
codesign --verify --deep --strict "$source_app"
destination="$HOME/Applications/Personal Dictation.app"
needs_permission_refresh=false
if [[ -d "$destination" ]] && ! cmp -s "$source_app/Contents/MacOS/PersonalDictation" "$destination/Contents/MacOS/PersonalDictation"; then
    needs_permission_refresh=true
fi
# An existing startup job may remain loaded after a normal Quit.
startup_label="gui/$(id -u)/com.murdockops.personaldictation"
has_startup=false
if launchctl print "$startup_label" >/dev/null 2>&1; then
    launchctl bootout "$startup_label"
    has_startup=true
fi
mkdir -p "$HOME/Applications"
ditto "$source_app" "$destination"
codesign --verify --deep --strict "$destination"
if [[ "$needs_permission_refresh" == true ]]; then
    tccutil reset Accessibility com.murdockops.personaldictation
    echo 'Updated build: re-enable Accessibility in the app and System Settings, even if the old switch showed on.'
fi
if [[ "$has_startup" == true ]]; then
    launchctl bootstrap "gui/$(id -u)" "$HOME/Library/LaunchAgents/com.murdockops.personaldictation.plist"
    echo 'Started in the background. Open settings from the waveform menu to enable permissions.'
else
    open "$destination"
fi
echo 'Enable Microphone and Accessibility in the app, then focus a text field and hold Fn.'
