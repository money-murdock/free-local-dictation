#!/bin/bash
set -euo pipefail
app="$HOME/Applications/Personal Dictation.app"
test -x "$app/Contents/MacOS/PersonalDictation" || { echo 'Install Personal Dictation first.' >&2; exit 1; }
test -d /Applications/Ollama.app || { echo 'Install Ollama in /Applications first.' >&2; exit 1; }
command -v python3 >/dev/null || { echo 'Python 3 is required to write the startup configuration.' >&2; exit 1; }
python3 - <<'PY'
import os
import plistlib
from pathlib import Path

home = Path.home()
folder = home / 'Library/LaunchAgents'
folder.mkdir(parents=True, exist_ok=True)
entries = {
    'com.murdockops.personaldictation': {
        'ProgramArguments': [str(home / 'Applications/Personal Dictation.app/Contents/MacOS/PersonalDictation'), '--background'],
        'KeepAlive': {'SuccessfulExit': False},
        'ThrottleInterval': 10,
        'ProcessType': 'Interactive',
    },
    'com.murdockops.personaldictation.ollama': {
        'ProgramArguments': ['/usr/bin/open', '-g', '-a', '/Applications/Ollama.app'],
    },
}
for label, options in entries.items():
    data = {'Label': label, 'RunAtLoad': True, 'LimitLoadToSessionType': 'Aqua', **options}
    path = folder / (label + '.plist')
    with path.open('wb') as stream:
        plistlib.dump(data, stream)
    os.chmod(path, 0o600)
    print('Configured:', path)
PY
domain="gui/$(id -u)"
launchctl enable "$domain/com.murdockops.personaldictation"
launchctl enable "$domain/com.murdockops.personaldictation.ollama"
if ! launchctl print "$domain/com.murdockops.personaldictation.ollama" >/dev/null 2>&1; then
    launchctl bootstrap "$domain" "$HOME/Library/LaunchAgents/com.murdockops.personaldictation.ollama.plist"
fi
if launchctl print "$domain/com.murdockops.personaldictation" >/dev/null 2>&1; then
    echo 'Dictation startup is already loaded. A deliberately quit app starts again at next login.'
elif pgrep -x PersonalDictation >/dev/null; then
    echo 'Dictation is already running. Startup and crash recovery will take over at next login.'
else
    launchctl bootstrap "$domain" "$HOME/Library/LaunchAgents/com.murdockops.personaldictation.plist"
fi
echo 'Startup enabled after login. Abnormal dictation exits restart; deliberate Quit is respected.'
