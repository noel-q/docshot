# DocShot for Windows (Tauri) — plan

Status: revised 18 Dec 2026 for full parity (Noel: "it has to be the same"). Waiting on Noel's yes before any build. Replaces the July C#/WPF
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
any stack. Tauri makes the easy 70% cheaper, not the hard 30%. Full parity strengthens the case:
it adds the clipboard window, Captures and a video timeline, all UI-heavy, and WebView2 plays
H.264 natively for the editor preview.

**Decision 18 Dec (Noel):** Windows must match Mac DocShot feature for feature. The
screenshot build is the base, not the target. "The same" here means the same features, behaviour
and product rules; keys, install and permissions follow Windows conventions where the macOS ones
don't exist (listed in §2).

## 2. Scope: full parity with Mac DocShot

The parity line is **Mac 1.2 as released**. Anything the Mac gains after that ships with a
Windows twin issue, so the two stop drifting. Feature list, from `main` (test build 7):

| Area | Mac feature | Windows build | Notes |
|---|---|---|---|
| App | Menu bar app, settings, launch at login (opt-in), first-run guide, light/dark, four themes, every action has a shown shortcut, daily update check with notice, easter eggs | Tray app, same settings and guide, Quiet tokens as CSS, `tauri-plugin-autostart`, GitHub releases check | The update check stays the one network call, as on the Mac. |
| Screenshots | Hotkey, hover window pick, drag region across displays, colour picker with Hex/RGB/HSL, drag-only magnifier, preview thumbnail (Copy/Save/Edit/Discard), discard prompt, capture sound | Freeze-frame per monitor, WGC capture, EnumWindows + cloak filter | Mixed DPI must be pixel exact. |
| Editor | Arrow, rectangle, ellipse, text, highlight, opaque redaction, crop, undo/redo, export sizes, single-key tools, Return to copy | Canvas editor at physical pixels | |
| Recording | Window or region, Record/Cancel confirm, status HUD with Stop (not captured), interruption handling (sleep, display loss), temp files never orphaned, audio off by default, system audio, microphone, both | WGC frames + Media Foundation H.264/AAC, WASAPI process loopback (self excluded), mic capture, one QPC clock | All five July spikes apply. |
| Video editor | Trim, split, reorder, delete, annotate, redact, undo, keeps the original | HTML `<video>` timeline (WebView2 plays H.264), export via Media Foundation plus a Rust overlay pass | Annotations anchored to source time, as on the Mac. |
| Output | Save MP4, GIF export (15 s, 10 MB, 960 px, 10 fps, silent, MP4 fallback), Copy GIF | Same guardrails | **Copy GIF is the parity risk:** Windows has no standard animated-GIF clipboard type. Likely file-on-clipboard (CF_HDROP) plus a registered `GIF` format; must be tested by pasting into Slack, Teams, Discord and WhatsApp. |
| Clipboard history | Off by default, opens on hotkey, search as you type including text in images, Return pastes into the previous app, pin, delete, limits on age/items/storage, excluded apps, pause, Clear, skips concealed content | Rust port of ClipboardKit (SQLite via rusqlite, same rules and retention), `AddClipboardFormatListener`, `Windows.Media.Ocr` for image text, paste via foreground restore + `SendInput` | Windows twins of the concealed markers: `ExcludeClipboardContentFromMonitorProcessing`, `CanIncludeInClipboardHistory = 0`, `Clipboard Viewer Ignore`. Coexists with Win+V rather than replacing it. |
| Captures | Recent screenshots with their marks, saved recordings | Same store as clipboard history | Needs the shared annotation JSON format (§3). |
| Float | Any image on top of other windows until closed | Always-on-top borderless window | |

**Forced differences, not cuts:** Windows has no Screen Recording or Accessibility permission, so
no permission screens, but honest "can't capture this window" states instead; Ctrl+Shift+Alt
replaces Ctrl+Option+Cmd; an installer replaces drag-to-Applications; Windows OCR languages
differ from Vision's.

**Out, same as the Mac:** accounts, cloud, telemetry, network calls in any capture path.

## 3. What's shared with the Mac app

Runtime code is **not** shared. Wrapping a Rust core into the shipped Swift app (UniFFI) would
mean re-testing a released app for no user benefit. Revisit only if a third platform appears.

What is shared, and how it stays in sync:

| Shared | How |
|---|---|
| Quiet design tokens | `Scripts/generate-quiet-tokens.py` already generates Swift from Quiet's `tokens.json`. Add a second output, `windows/src/styles/quiet-tokens.css`. One source, two generated files, no hand-copied values. |
| Behaviour | `shared/fixtures/*.json` golden cases for the pure logic both apps have: export sizes, display geometry and crop maths, annotation hit-testing, later the recording reducer and video project edits. Swift tests and Rust tests both read them, so a rule change breaks both suites. |
| Product contract | A refreshed `windows/docs/PARITY_CHECKLIST.md`. The July one is out of date: its "no silent history" rule predates Mac 1.1's opt-in clipboard history and Captures. |
| Assets and copy | App icon, capture sound, onboarding text, error wording (rewritten where Windows differs, e.g. there is no Screen Recording permission). |
| Annotation file format | A JSON schema for marks, needed for Captures; both apps read and write it. |
| Clipboard rules | ClipboardKit's `RecordingRules`, `Retention`, `HistoryReducer` and `SearchText` tests become fixtures, so both stores keep and drop exactly the same things. |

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
| 1 | Overlay lag or white flash: a web view window per monitor may be slow to show on hotkey. | Freeze-frame first (opaque window showing the snapshot, so no transparent web views). Pre-warm one hidden overlay per monitor at launch. **Kill test in phase 1:** if hotkey to overlay is over 250 ms on Noel's PC, the overlay goes native (Win32 window drawn from Rust) and web views stay for editor and settings only. |
| 2 | Mixed-DPI coordinates (bit the July build). | Per-monitor DPI v2 from the start; port `DpiRoundTripTests` as fixtures; test on the real two-monitor rig. July finding: monitor queries made before DPI awareness is set return virtual bounds. |
| 3 | WGC still capture of a static window only emits its first frames (July spike 2). | Still capture takes the first frame and never waits for another. Recording later uses duplicate-last-frame. |
| 4 | Recording audio: WGC has no audio; loopback starts after the first frame; self-audio exclusion. | All proven in July spikes 3 and 5: one QPC clock, explicit initial silence, process loopback with `EXCLUDE_TARGET_PROCESS_TREE`. Port the C++ probes, don't rediscover. |
| 5 | Default hotkey: Ctrl+Option+Cmd has no Windows twin; Win+Shift+S and often PrtScn belong to Snipping Tool. | Default Ctrl+Shift+Alt+S, rebindable, conflict shown rather than silent failure. |
| 6 | Idle footprint of web views in the tray. | Close editor windows when done; measure idle memory at the end of phase 1 and set a budget then. |
| 7 | SmartScreen on unsigned builds. | Unsigned builds for Noel while building. Signing (e.g. Azure Trusted Signing or a certificate) is a phase 6 decision with a price attached. |
| 8 | Two apps drift, and a Tier C project grows a maintenance tax. | Shared tokens and fixtures, the parity checklist, and a Windows twin issue for every Mac feature after 1.2. Lighter ceremony than the Mac units: one build, one review, one device check per phase, not per unit (per the Nov retro). |
| 9 | Agents can't see Windows UI from the cloud. | Windows CI for build and tests; Noel's PC for each phase's device check; a Remote Control session on the PC when a builder needs to run it. |
| 10 | Copy GIF has no clean Windows equivalent. | Throwaway probe in phase 0, so a surprise doesn't arrive in March. |
| 11 | `SetForegroundWindow` rules can block paste-back into the previous app. | Probe in phase 0; fall back to "copied, press Ctrl+V" rather than failing silently. |

## 6. Phases and dates

Size check: the Mac app is about 22,600 lines of Swift plus 10,800 lines of tests, built from
July to December. Full parity is several times the screenshot-only plan. It can't land before the
pilot, and it shouldn't take Noel's attention during it. Agents build; Noel's time goes on device
checks, batched.

| Phase | When | Built by agents | Noel's time | Done when |
|---|---|---|---|---|
| 0. Set-up | now to 21 Dec | Tag the C# branches `archive/windows-csharp-2026-07` (no deletes). Scaffold `windows/`, Windows CI, token CSS output, first fixtures. Throwaway probes for Copy GIF and paste-back (risks 10, 11). | None beyond this review. | CI builds an empty tray app on Windows. |
| 1. Capture | 22 Dec to 4 Jan (pilot buffer) | Tray, hotkey, freeze-frame, per-monitor overlay, window pick, colour picker, magnifier, preview, Copy/Save/Discard. Overlay latency test (risk 1). | About 1 h on the PC. | Pixel exact on the two-monitor rig, overlay under 250 ms, PNG pastes into Slack, Discord and Paint. |
| 2. Editor and app shell | 5 Jan to 1 Feb (pilot) | Full editor, settings, themes, guide, shortcuts, launch at login, Float, update check. Background only. | Capped at 30 min a week; pauses if the pilot needs him. | The screenshot side matches Mac 1.2. |
| 3. Recording | Feb | WGC + Media Foundation recording, HUD, interruptions, temp lifecycle, system audio and mic with self exclusion. | One batched 2 h session at the end of Feb (audio, sleep, unplugging a monitor). | Recording rows of the parity checklist pass. |
| 4. Video editor and GIF | late Feb to mid Mar | Timeline, trim/split/reorder/delete, annotate, redact, MP4 export, GIF, Copy GIF. | About 1 h, mostly pasting GIFs into apps. | Video rows pass; Copy GIF approach recorded. |
| 5. Clipboard history and Captures | mid to end Mar | ClipboardKit port, listener, OCR search, paste-back, pins, limits, exclusions, pause, Clear, Captures. | About 1 h. | Clipboard rows pass; concealed content is never stored. |
| 6. Ship Windows 1.2 | early Apr | Installer, signing, README, full parity checklist run. | About 1 h, plus the signing decision. | A second PC installs it and every checklist row passes. |

**What full parity does to the dates, honestly:**

- The screenshot-only plan had a usable 0.1 in February. Full parity moves the first release to
  **early April 2027**, with nothing public before then. Releasing the capture build early as a
  preview would break "it has to be the same", so it isn't planned.
- **The pilot is protected:** nothing in phases 1 and 2 needs more than 30 min a week of Noel.
- **February is the crunch.** Phase 3, the hardest native work, overlaps Jarvis (starts 2 Feb,
  about 5 h a week). Agents can build both, but Noel's device checks for both land in the same
  month. If one has to give, move Jarvis back two weeks or let phase 3 slip, not both.
- **April collides with Hayo's store apps (5 Apr to 5 May).** If phase 6 isn't done by 4 Apr, it
  waits until May rather than competing with the store launch.
- Mac 1.2 keeps priority in December: the sleepytoken review and the 1.2 preview test come first.
  1.2 is also the parity line, so Windows needs it finished to have a fixed target.

## 7. Rules for this work

- Branch from `main` as `windows/<slug>`; never push to `main`; merges need Noel's yes.
- Nothing under `windows/` or `shared/` is referenced by the Xcode project, so Windows work can't
  break the Mac build. The token script change is the only Mac-side edit, and it must leave
  `QuietTokens.swift` byte-identical.
- No AI attribution in commits or PRs; commits as Noel Quadri with the noel-q noreply address.
