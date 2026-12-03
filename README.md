# Free Local Dictation for Mac

**Hold Fn. Speak naturally. Release to insert clearer text. No subscription or paid API.**

Personal Dictation is a small, open-source Mac menu bar app from MurdockOps. It combines local Whisper speech recognition with local Ollama text cleanup: remove filler words and false starts, fix punctuation, and keep your natural tone.

Built with Codex and tested on an M4 Pro Mac with 24 GB RAM. The author confirmed version 0.1.9 in Hermes, the ChatGPT desktop app and a Codex session hosted in VS Code. Terminal and iTerm paste routes have automated policy coverage but still need broader real-world testing.

This is an independent, early-stage alternative inspired by the dictation workflow of tools such as Wispr Flow. It is not affiliated with Wispr Flow and does not reproduce every feature.

**Latest source: 0.1.9.** See [release notes](CHANGELOG.md). Existing users should follow the update steps below.

## What “free” means

- App source is MIT licensed. Use it, modify it, and share it.
- No subscription, app account, paid transcription API, or hosted inference service is required.
- You supply a compatible Mac, local storage, and the computing power. Initial setup and model downloads are required.
- Source and setup scripts are provided. There is currently no signed/notarized one-click installer or hosted service.

## Requirements

- Apple Silicon Mac, macOS 14 or newer. Intel Macs, Windows, Linux and mobile are not supported by these setup scripts.
- Swift 6+ command-line tools. Install Apple's tools with `xcode-select --install` if needed.
- [Homebrew](https://brew.sh) and the [Ollama Mac app](https://ollama.com/download/mac).
- Enough disk space for several GB of models and build files. Tested hardware has 24 GB RAM; performance on smaller Macs is not yet established.

Ollama runs `qwen2.5:7b` locally. Speech uses the English `small.en` Whisper model through Homebrew's `whisper.cpp` runtime. The runtime path is `/opt/homebrew/bin/whisper-cli`.

## Get started

Open Terminal and run:

```sh
git clone https://github.com/money-murdock/free-local-dictation.git
cd free-local-dictation
bash scripts/setup.sh
bash scripts/install.sh
```

`setup.sh` checks prerequisites, installs whisper.cpp if missing, downloads only missing models, verifies the speech model's SHA-256, and builds the app. If Ollama is closed, it opens the installed Mac app. Downloads can take time.

`install.sh` copies the built app into `~/Applications/Personal Dictation.app` and opens it. If an older copy is running, quit it from its waveform menu first. When the executable changes, the installer resets this app’s stale Accessibility grant; enable the new build in System Settings afterward.

In Personal Dictation:

1. Enable **Microphone** and **Accessibility**. Approve the macOS requests yourself.
2. In **System Settings → Keyboard**, set **Press Globe/Fn key to → Do Nothing**. Turn off competing Fn dictation shortcuts in other apps.
3. Keep Ollama running. Click **Check Local Models** to verify the cleanup model.
4. Click the text input you want to use. Hold **Fn**, speak, and release. Wait for processing to finish.
5. Review the text before pressing Enter or sending it.

You can close both app windows with the red close button and leave their menu bar processes running. Choosing **Quit** stops them.

## Start automatically after login

After installation, run:

```sh
bash scripts/enable-startup.sh
```

This configures per-user LaunchAgents for Personal Dictation and the Ollama Mac app. Dictation starts quietly at login and restarts after abnormal exits. Deliberate Quit is respected. If dictation is already running, its crash supervision takes over at the next login without starting a duplicate instance. The Ollama entry starts the app at login; it does not supervise later Ollama failures. A frozen process is not the same as a crash.

The Fn monitor checks for disabled/invalid event taps every two seconds and resets after wake. A stopped microphone cancels the current recording. Physical sleep/wake and device handoff still need broader testing; no app can promise every custom text widget will accept paste.

To remove startup, unload each job and delete its named file from `~/Library/LaunchAgents`:

```sh
launchctl bootout "gui/$(id -u)/com.murdockops.personaldictation"
launchctl bootout "gui/$(id -u)/com.murdockops.personaldictation.ollama"
```

The files are `com.murdockops.personaldictation.plist` and `com.murdockops.personaldictation.ollama.plist`. Unloading the dictation job stops the managed app.

## Codex and terminal sessions

The paste route supports macOS Terminal, iTerm2, VS Code and VS Code Insiders. It uses the app active at Fn-down, so it is not tied to a conversation, repository, folder, window or tab.

Keep the intended prompt focused until processing finishes. Switching apps, clicking elsewhere or typing while it processes prevents automatic insertion. Paste does not press Enter. Terminal and VS Code destinations receive one paragraph with newlines, tabs and control characters replaced by spaces.

The app does not inspect the foreground terminal program: the same behavior can paste into a shell or another prompt in those apps. Review what you dictated before submitting it. Secure keyboard input disables the fallback.

## Privacy and behavior

- Speech recognition and text cleanup run locally. Cleanup requests go to `http://127.0.0.1:11434` using the named local Ollama model.
- The app contains no analytics or remote inference endpoint. Dependency/model downloads still use the internet; third-party apps have their own settings and behavior.
- Temporary recordings and intermediate speech-recognition files are deleted after normal processing or cancellation. The last transcript remains in app memory until cleared or quit. An abnormal crash can interrupt cleanup.
- Accessibility identifies and checks normal editable fields; delivery uses standard paste so editor input handlers run. Some editors may still require manual **Copy Last Text**.
- Editable text fields use app-targeted Cmd+V, including Hermes and ChatGPT. Direct Accessibility writes are avoided because editors may report success without updating their content. When a field is accessible, secure-field, editability, focus and selection checks still apply. Terminal, iTerm and VS Code use application targets because their Accessibility text may represent scrollback. This intentionally leaves the latest dictation on your clipboard. Clipboard-history tools may retain it.
- Where an app exposes no editable field, the fallback can verify app/activity state but cannot inspect that field. Focus the intended input before dictating.
- **Esc** cancels. Recordings under 0.35 seconds or without sustained signal are ignored. The recording limit is three minutes per hold.
- Cleanup can make mistakes. Content-retention checks reject heavily changed responses, but do not guarantee semantic accuracy. If cleanup fails, the original transcript is available for manual copy.
- Local diagnostics record the last insertion stage, target bundle ID, role/flags and error codes in `~/Library/Application Support/Personal Dictation/insertion.json`. They exclude dictation, field values, selections and window titles. Use **Copy Insertion Details** for troubleshooting.

## Updating and permissions

Quit Personal Dictation from its waveform menu, then run from your checkout:

```sh
git pull --ff-only
bash scripts/setup.sh
bash scripts/install.sh
```

Re-enable Accessibility for the rebuilt app before testing Fn. Microphone permission may also need approval. The settings switch can appear enabled while macOS is rejecting an older executable signature.

This app is ad-hoc signed for personal use. It is not notarized. No paid Apple developer account is needed to build it, but replacing its executable can invalidate its previous macOS permissions.

If Fn stops triggering after an update, check the app window. It must show **Microphone: enabled** and **Accessibility: enabled**. An old enabled switch in System Settings may not represent valid trust for a rebuilt executable.

First try quitting and reopening the app. If the entry remains stale, reset only this app's Accessibility grant:

```sh
tccutil reset Accessibility com.murdockops.personaldictation
```

Then click **Enable Accessibility** in the app and enable its fresh entry in System Settings. macOS may require authentication. Alternatively, remove and re-add the installed app through the Accessibility list. Do not disable system security protections.

## Build and check

After dependencies and models are installed:

```sh
bash scripts/build.sh
swift run --scratch-path .build PolicyChecks
python3 scripts/smoke.py
```

The standalone Swift runner works with command-line tools; full Xcode/XCTest is not required. The current suite includes 29 core behavior checks. Smoke checks require local models and use generated speech to test real transcription, cleanup, silence, isolated clicks, and conservative rejection of instruction-like dictation.

The app bundle is written to `dist/Personal Dictation.app`. Models, generated apps, logs, credentials and build caches are not included in this repository.

## Credits and license

The app code is available under the [MIT License](LICENSE). Dependencies and model weights have their own licenses; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

Built by Dustin Murdock / MurdockOps with Codex. Contributions and clear, reproducible bug reports are welcome. Please omit dictated text and private information from public issues.
