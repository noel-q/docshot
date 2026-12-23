# Overlay speed test

Throwaway test behind the framework choice: can a web view show the frozen screen fast enough, or does the capture
screen need native drawing? It compares WPF with WebView2, the engine Tauri uses on Windows. The host here is .NET, so
this measures the engine and not Tauri itself; repeat the check once the Tauri shell exists.

The test code is a local spike and isn't in the repo, like other `spikes/` folders. It saves no pictures. "Key to visible" starts at the capture and ends when the overlay's marker colour is read back off the real
screen on every monitor.

## In the real app, 23 December 2026

The Tauri app takes about 175 ms from shortcut to capture screen on the same PC, and 225 ms the first time in a debug
build. The difference from the figures below is handing the picture to the page and drawing the toolbar. All 1,500 pixels
sampled on screen matched.

## Test results, 23 December 2026

Two 1920 × 1080 monitors, RTX 5070 Ti, Windows 11. Pass mark: 250 ms, no flash, exact pixels.

| | WPF, two windows | WebView2, two windows | WebView2, one window over both |
| --- | --- | --- | --- |
| Key to visible, median (two runs) | 47, 47 ms | 61, 53 ms | 48 ms (one run) |
| Key to visible, slowest | 81 ms | 80 ms | 95 ms |
| Flashes | 0 of 30 | 0 of 30 | 0 of 20 |
| Wrong pixels (every 7th pixel checked) | none | none | none |
| Frame time drawing a growing line, median | 6.9 ms | 7 ms | 14 ms |
| Private memory when idle, test buffers included | about 310 MB | about 630 MB | about 910 MB |

**Outcome:** WebView2 passes, so Tauri stays. One window over all monitors opens as fast and lets regions and marks
cross screens. It repaints more slowly, so finished marks sit on their own layer and only the live one is redrawn.

**Not covered:** monitors at different scaling (both were 1920 × 1080 here), slower PCs, and real pointer lag. The
memory figures include the test's own buffers but are high enough to need a budget in the real app.
