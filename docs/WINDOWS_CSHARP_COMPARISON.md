# Tauri or C# for Windows: the same app, measured

**For:** the two of us deciding which version to carry on with.
**Status:** measured 24 December 2026. Not decided.

The app on `windows/capture-workflow` (Tauri: TypeScript and Rust) was rebuilt feature for feature in C# and WPF on
`windows/csharp-capture-workflow`. One script then used the release build of each with the same real keys and mouse movements.

## Results

One PC, two 1920 × 1080 monitors, Windows 11. Release builds.

| | Tauri | C# |
| --- | --- | --- |
| Shortcut to capture screen | 130 to 177 ms | 47 to 62 ms, 126 ms the first time |
| Whole monitor copied | 213 to 233 ms | 66 to 84 ms |
| Own memory, just started | 178 MB | 78 MB |
| Own memory, four monitor captures on cards | 549 MB | 303 MB |
| Own memory, once the cards have gone | 493 MB | 65 MB |
| All memory in use then, shared parts included | 561 MB | 154 MB |
| Processes | 8 | 1 |
| Setup file | 2.2 MB | 50 MB |
| Installed | 10 MB, plus WebView2, which Windows 11 has | 150 MB, with .NET included |
| Network | WebView2 contacts Microsoft by itself | No browser engine |
| Languages | TypeScript, Rust and CSS | C# |

Both passed the same checks: exact pixels, the clipboard, the keyboard going back to the app in use, card keys, pins, Edit and
Esc.

## How closely they match

- **Rules:** the 49 tests of the capture rules were carried over, and pass.
- **Drawing:** 48 drawings were made by both and compared. Text measures the same, and lines, boxes, arrows, redactions and
  blurs are the same or within a shade or two. Round shapes and the edges of letters differ slightly in how they are smoothed.
- **Interface:** same layout, icons, colours and wording, in light and dark.

What differs: tooltips and the pointer for turning a mark are WPF's own, and C# can't yet order a line that mixes left-to-right
and right-to-left writing.

Since these measurements, both have gained a settings window where every shortcut can be changed. Only the C# version can
start with Windows, has themes and an accent colour, and has the smaller card that closes after copying or saving.

## What the numbers don't say

- C# draws with the graphics card only while the capture screen is open. Left on, its driver held over 100 MB. Without it,
  dragging across two monitors ran at about 25 frames a second.
- The Tauri version hasn't had the same work on memory, so its figures could come down. Its browser engine sets a floor.
- Not measured for either: other PCs, high-resolution or mixed-scaling monitors, and recording.
