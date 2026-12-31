# DocShot

<p align="center">
  <img src="docs/media/docshot-icon.png" alt="DocShot app icon" width="128">
</p>

<p align="center">
  A quiet macOS menu bar tool for screenshots, recordings and clipboard history.<br>
  Local-first: what you capture or copy stays on your Mac.
</p>

<p align="center">
  <strong>Swift 6</strong> · <strong>SwiftUI</strong> · <strong>AppKit</strong> · <strong>ScreenCaptureKit</strong> · <strong>Vision</strong>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/media/clipboard-dark.png">
    <img src="docs/media/clipboard-light.png" alt="DocShot clipboard history with an image item selected and the text read from it shown in the preview" width="780">
  </picture>
</p>

## Install

1. Download the latest `.dmg` from [Releases](https://github.com/noel-q/docshot/releases).
2. Open it and drag **DocShot** into **Applications**.
3. Open DocShot from Applications. It lives in the menu bar, not the Dock.
4. Allow **Screen Recording** when macOS asks; DocShot needs it to take screenshots. If you use
   clipboard history, it also asks for **Accessibility** so it can paste into the app you were using.

From build 4, builds are signed with Developer ID and notarised by Apple, so they open without a
security warning. Needs macOS 14 or later. DocShot checks for a newer build once a day and tells you when
there is one; to update, download it and replace the copy in Applications.

## What it does

DocShot lives in the menu bar and keeps every capture explicit: pick exactly what to capture, mark
it up, then paste, save or close it. Clipboard history is there if you want it, and off until you
switch it on. No account, no cloud, no analytics.

### Screenshots

- `⌃⌥⌘S` from any app (rebindable). The screen freezes: click a window, or drag an exact region across
  displays.
- Mark it up right there, before or after choosing the region: arrows, lines, a pen, shapes, text,
  numbered steps, highlights, blur, pixelate and opaque redaction, each on a single key.
- **Each screenshot is copied to the clipboard as soon as you take it**, replacing what was there. Turn off
  "Copy automatically" in Settings, under Capture, to copy only when you choose Copy. `⌃⌥⌘C` always copies.
- A small preview offers Copy, Save, Edit, Float and Recapture, and never blocks the next capture.
- The editor adds crop, export sizes, and any colour from a picker or from the screen.
- Use redaction for secrets: blurred or pixelated text can sometimes be recovered.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/media/editor-dark.png">
    <img src="docs/media/editor-light.png" alt="DocShot screenshot editor with a box, an arrow and a note on a release checklist" width="780">
  </picture>
</p>

### Recordings

- `⌃⌥⌘R` to start and stop. Record a window or a region; system audio is opt-in.
- Edit before you save: trim, split, annotate and redact, keeping the original.
- Save as MP4, export a GIF for clips up to 15 seconds, or **Copy GIF** straight to the clipboard and
  paste it into Messages, Slack or Mail.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/media/video-editor-dark.png">
    <img src="docs/media/video-editor-light.png" alt="DocShot video editor with a recording, the timeline and the trim controls" width="780">
  </picture>
</p>

### Clipboard history and Captures

- `⌃⌥⌘V` opens it from any app. Search as you type, including the text inside images, which is read on
  your Mac.
- Return pastes into the app you were in. Pin what you reuse; delete what you don't.
- Limits on age, items and storage, apps it never reads, pause, and Clear.
- **Captures** keeps your recent screenshots, with their marks, and your saved recordings.
- **Float** keeps any image on top of your other windows until you close it.

### Look and feel

- Light, dark or the same as macOS. Four colour themes, or any accent colour you like. A short guide on first launch.
- Every action has a keyboard shortcut, shown where you use it. Change or remove any of those for taking a screenshot,
  the capture screen and the preview in Settings, under Shortcuts.
- After a screenshot, a small preview shows icons for what to do with it. Point at one to see what it does and its shortcut.
  Copying or saving from the preview closes it.
- Point at a preview to use its keys. The app you are in keeps the keyboard the rest of the time, unless you turn on
  **Give the card the keyboard after a screenshot** in Settings, under Capture.

## Privacy by design

- Everything you capture or copy stays on your Mac. Nothing is uploaded, synced or tracked.
- Screen recording permission is used only for the capture or recording you start.
- No screenshot is saved to a file until you choose Save. If you switch clipboard history on, Captures also
  keeps your recent screenshots on your Mac.
- Screenshots are copied to the clipboard automatically unless you turn that off in Settings, under
  Capture. Recordings are never copied unless you choose Copy GIF.
- Clipboard history is off by default, skips anything a password manager marks as concealed, never reads
  the apps you exclude, and is stored only for your user account.
- The one network request is a daily check of this repository's releases for a newer build. It sends
  nothing about you, and you can turn the notice off.

## Support

DocShot is free. If it saves you time, you can support it on
[Ko-fi](https://ko-fi.com/noelq) or through [GitHub Sponsors](https://github.com/sponsors/noel-q).

## Run locally

### Requirements

- macOS 14 or later
- Xcode 16 or later / Swift 6

Open `DocShot.xcodeproj`, choose the **DocShot** scheme, run on **My Mac**, and grant Screen
Recording permission when macOS asks. Builds from Xcode are Apple Development-signed for local
development; release builds from build 4 on are signed with Developer ID and notarised.

### Create a local test package

On a Mac with Xcode and the configured Apple Development signing identity, create a release-build
drag-to-Applications DMG with:

```bash
./Scripts/package-development-dmg.sh
```

The result is `dist/DocShot-macos-development.dmg`. Open it, drag **DocShot** to the Applications
shortcut, then eject the disk image. Testers do **not** need Xcode.

For a ZIP instead, use:

```bash
./Scripts/package-development-app.sh
```

The package is written to `dist/DocShot-macos-development.zip` and contains `DocShot.app`.
Both scripts refuse to overwrite an existing package and verify the app's code signature before
creating it. Use a fresh `dist/` directory or pass a custom output directory:

```bash
./Scripts/package-development-dmg.sh /path/to/output
./Scripts/package-development-app.sh /path/to/output
```

These are **development testing packages**, not public releases. They are signed with an Apple
Development identity and are not notarised. A recipient may need to use Finder's **Open** action to
accept macOS's warning. A DMG improves installation, but does not remove that warning. Avoid
redistributing either package as a production installer.

## Verify

```bash
swift test
xcodebuild test -project DocShot.xcodeproj -scheme DocShot -destination 'platform=macOS'
./Scripts/audit-test-parity.sh
```

The current suite covers the pure capture, recording, output, editor, cleanup, and timing logic
through both SwiftPM and Xcode test paths. Device-level checks are tracked in
[docs/DEVICE_VERIFICATION.md](docs/DEVICE_VERIFICATION.md).

## Architecture

- [Recording architecture](docs/RECORDING_ARCHITECTURE.md)
- [Video editor architecture](docs/VIDEO_EDITOR_ARCHITECTURE.md)
- [Test architecture](docs/TEST_ARCHITECTURE.md)

## Status

DocShot is a native macOS app in active development. The code on `main` is version 1.1, as shipped
in test build 5: screenshots, recording, the editors, GIF export, clipboard history, Captures, text in
images, Float and the new look shown above. It is in a two-week test with a few people until
11 December 2026. Windows support follows once macOS is stable.

Test builds are signed with Developer ID and notarised by Apple from build 4.
