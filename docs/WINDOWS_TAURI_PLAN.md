# DocShot for Windows (Tauri) — plan

Status: proposed 17 Dec 2026, waiting on Noel's yes before any build. Replaces the July C#/WPF
plan (`docs/WINDOWS_PORT_PLAN.md` on the paused `windows/*` branches), which stays as reference.

## 1. The call, and what it costs

DocShot for Windows is built with **Tauri v2 (Rust back end, web UI)**, not a second hand-built
native app. The Mac app stays Swift. This is a new branch line, not a rewrite of the Mac app.

What the switch throws away from July: ~57 C# files (WPF shell, overlay, settings, HUD, fakes) and
100 passing xUnit tests. What it keeps: everything that was actually hard to learn. The five W0
spikes were C++ against raw Win32/WinRT, and the `windows` crate calls the same APIs one to one,
so their findings carry straight over (see §5). The C# Core models and tests are a translation of
the Swift models, so they become the spec for the Rust port rather than lost work.

Why it's still the right call: the editor, settings, onboarding and clipboard UI are far cheaper
in HTML canvas than in WPF, Tauri gives tray, global shortcut, dialogs, autostart, single
instance and an updater as maintained plugins, and the Windows build doubles as a Rust/Tauri
portfolio piece. What it doesn't change: capture, recording and audio are native Windows work in
any stack. Tauri makes the easy 70% cheaper, not the hard 30%.

Honest counterpoint to keep in view: Windows 11's Snipping Tool already does region capture,
basic markup, text extraction and recording. DocShot for Windows earns its keep through the
editor (opaque redaction, arrows, export sizes), the same workflow on the Mac and the PC, and
the quiet, local-only product rules. If after Phase 1 it doesn't beat Win+Shift+S on Noel's own
PC, stop there.

## 2. Scope

**Windows 0.1 (the target):** screenshots only, at Mac 1.1 quality.

- Tray icon with menu, launch at login, single instance.
- Global hotkey, rebindable, with a visible conflict state when another app owns it.
- Freeze-frame capture of every monitor, then one overlay per monitor: drag a region across
  displays or hover to pick a window. Mixed DPI must be pixel exact.
- Preview with Copy, Save, Edit, Discard.
- Editor: arrow, rectangle, ellipse, text, highlight, opaque redaction, crop, undo/redo, export
  sizes, single-key tools, Enter to copy.
- Clipboard PNG written as both registered `"PNG"` and `CF_DIB`.
- Settings (JSON in `%APPDATA%\DocShot`), light and dark, the four colour themes, short first-run
  guide.

**Later, each its own decision:** recording (MP4, then audio, then GIF), the video editor,
clipboard history, Captures, OCR (`Windows.Media.Ocr`), Float. Clipboard history is the one to
question hardest, since Windows already has Win+V.

**Out, same as the Mac:** accounts, cloud, telemetry, network calls in any capture path.

## 3. What's shared with the Mac app

Runtime code is **not** shared. Wrapping a Rust core into the shipped Swift app (UniFFI) would
mean re-testing a released app for no user benefit. Revisit only if a third platform appears.

What is shared, and how it stays in sync:

| Shared | How |
|---|---|
| Quiet design tokens | `Scripts/generate-quiet-tokens.py` already generates Swift from Quiet's `tokens.json`. Add a second output, `windows/src/styles/quiet-tokens.css`. One source, two generated files, no hand-copied values. |
| Behaviour | `shared/fixtures/*.json` golden cases for the pure logic both apps have: export sizes, display geometry and crop maths, annotation hit-testing, later the recording reducer and video project edits. Swift tests and Rust tests both read them, so a rule change breaks both suites. Only for logic Windows actually builds. |
| Product contract | A refreshed `windows/docs/PARITY_CHECKLIST.md`. The July one is out of date: its "no silent history" rule predates Mac 1.1's opt-in clipboard history and Captures. |
| Assets and copy | App icon, capture sound, onboarding text, error wording (rewritten where Windows differs, e.g. there is no Screen Recording permission). |
| Annotation file format | Later: a JSON schema for marks so a capture with marks could open on either app. Not needed for 0.1. |

## 4. Shape

```text
windows/                     Tauri v2 app (Rust 2024, tauri 2.13+)
  src-tauri/
    src/capture/             freeze-frame per monitor (WGC via windows-capture, GDI fallback only)
    src/windows_list/        EnumWindows + DWMWA_CLOAKED filtering, own PID excluded
    src/clipboard/           "PNG" + CF_DIB via the windows crate
    src/hotkey.rs            tauri-plugin-global-shortcut (RegisterHotKey, never a keyboard hook)
    src/core/                pure Rust models ported from Swift/C#, unit tested on Linux CI
  src/                       TypeScript + Vite, no heavy framework; canvas editor and overlay
shared/fixtures/             golden JSON cases read by both test suites
```

- Snapshots reach the web view through a custom `docshot://` protocol serving bytes from memory,
  not base64 over IPC.
- The editor draws and flattens at physical pixel resolution on canvas; one drawing path, with a
  pixel test against fixtures.
- CI: a Windows GitHub Actions job builds the app and runs Rust tests on every push to the
  branch, and keeps the build as an artefact for Noel to run. Linux CI runs `core` tests.

## 5. Risks

| # | Risk | Mitigation |
|---|---|---|
| 1 | Overlay lag or white flash: a web view window per monitor may be slow to show on hotkey. | Freeze-frame first (opaque window showing the snapshot, so no transparent web views). Pre-warm one hidden overlay per monitor at launch. **Kill test in Phase 1:** if hotkey to overlay is over 250 ms on Noel's PC, the overlay goes native (Win32 window drawn from Rust) and web views stay for editor and settings only. |
| 2 | Mixed-DPI coordinates (bit the July build). | Per-monitor DPI v2 from the start; port `DpiRoundTripTests` as fixtures; test on the real two-monitor rig. July finding: monitor queries made before DPI awareness is set return virtual bounds. |
| 3 | WGC still capture of a static window only emits its first frames (July spike 2). | Still capture takes the first frame and never waits for another. Recording later uses duplicate-last-frame. |
| 4 | Recording audio (later): WGC has no audio; loopback starts after the first frame; self-audio exclusion. | All proven in July spikes 3 and 5: one QPC clock, explicit initial silence, process loopback with `EXCLUDE_TARGET_PROCESS_TREE`. Port the C++ probes, don't rediscover. |
| 5 | Default hotkey: Ctrl+Option+Cmd has no Windows twin; Win+Shift+S and often PrtScn belong to Snipping Tool. | Default Ctrl+Shift+Alt+S, rebindable, conflict shown rather than silent failure. |
| 6 | Idle footprint of web views in the tray. | Close editor windows when done; measure idle memory at the end of Phase 1 and set a budget then. |
| 7 | SmartScreen on unsigned builds. | Unsigned zip/installer for Noel and testers. Signing (e.g. Azure Trusted Signing or a certificate) is a Phase 3 decision with a price attached. |
| 8 | Two apps drift, and a Tier C project grows a maintenance tax. | Shared tokens and fixtures, the parity checklist, and screenshots-only scope. Lighter ceremony than the Mac units: one build, one review, one device check per phase, not per unit (per the Nov retro). |
| 9 | Agents can't see Windows UI from the cloud. | Windows CI for build and tests; Noel's PC for each phase's device check; a Remote Control session on the PC when a builder needs to run it. |

## 6. Phases, sized around the Hayo pilot

Noel's time is the scarce resource, so each phase says how much of it it needs.

| Phase | When | Built by agents | Noel's time | Done when |
|---|---|---|---|---|
| 0. Set-up | now to 21 Dec | Tag the C# branches `archive/windows-csharp-2026-07` (no deletes). Scaffold `windows/` Tauri app, Windows CI, token CSS output, first fixtures. | 10 min: read this, say yes or change it. | CI builds an empty tray app on Windows. |
| 1. Snap | 22 Dec to 4 Jan (pilot buffer) | Hotkey, freeze-frame, per-monitor overlay, region and window pick, Copy and Save. Overlay latency test (risk 1). | About 1 h: install the CI build on the PC, try both monitors, answer "better than Win+Shift+S?". | Pixel-exact capture on the two-monitor rig, overlay under 250 ms, PNG pastes into Slack/Discord and Paint. |
| 2. Mark up | 5 Jan to 1 Feb (pilot) | Preview, editor tools, undo, export sizes, settings, themes. Background only. | Capped at 30 min a week; pauses entirely if the pilot needs him. | Editor parity with Mac 1.1 for the 0.1 scope, fixtures green on both apps. |
| 3. Ship 0.1 | Feb, alongside Jarvis (starts 2 Feb) | Installer, launch at login, first-run guide, updater, README section. | About 1 h, plus the signing decision. | Windows 0.1 release on GitHub that a second PC can install. |
| 4+. Recording and the rest | not scheduled | Port July spikes into a recording milestone, then GIF, then others. | Decided after 0.1 | Each its own plan. |

Mac 1.2 keeps priority over this in December: the sleepytoken review and the 1.2 preview test come
first if they compete for Noel's time.

## 7. Rules for this work

- Branch from `main` as `windows/<slug>`; never push to `main`; merges need Noel's yes.
- Nothing under `windows/` or `shared/` is referenced by the Xcode project, so Windows work can't
  break the Mac build. The token script change is the only Mac-side edit, and it must leave
  `QuietTokens.swift` byte-identical.
- No AI attribution in commits or PRs; commits as Noel Quadri with the noel-q noreply address.
