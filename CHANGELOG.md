# Changelog

## 0.1.9

- Use standard app-targeted paste for editable fields. Avoid direct Accessibility writes that could falsely report success without inserting words in ChatGPT or Hermes.
- Preserve paragraphs in chat editors; keep terminal input flattened without sending Enter.
- Detect disabled or invalid Fn event taps and recreate monitoring during the permission poll.
- Reset keyboard and focus state after sleep/wake.
- Cancel promptly when microphone recording stops unexpectedly.
- Support quiet `--background` launch and optional login startup with abnormal-exit recovery.
- Refresh stale Accessibility grants when installing a changed executable. Users must enable the new build themselves.
- Add insertion-attempt timestamps without recording dictated text.

The author confirmed this version in Hermes, ChatGPT desktop and Codex in VS Code. Automated coverage includes 29 core checks plus real local transcription and cleanup. Reboot, sleep/wake and microphone-disconnect behavior still need broader hardware testing. Custom inaccessible editors, secure fields and frozen processes are not universally supported.

## Initial public source

The original public snapshot was 0.1.6. Upgrade to 0.1.9 for the fixes above.
