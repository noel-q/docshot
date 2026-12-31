# DocShot for Windows

In development, for the two of us to use and test. Builds aren't signed. Plans:
[capture workflow](../docs/WINDOWS_CAPTURE_WORKFLOW.md) and [PR 19](https://github.com/noel-q/docshot/pull/19).

## Build and run

You need Node, [Rust](https://rustup.rs) and the Visual Studio C++ build tools.

```powershell
npm install
npx tauri build --no-bundle
.\src-tauri\target\release\docshot.exe
```

### Make the installer

`npx tauri build` also makes `src-tauri/target/release/bundle/nsis/DocShot_<version>_x64-setup.exe`. The first time, it
downloads the installer tools (NSIS) from Tauri's GitHub and checks them.

- It installs for the current user, in `%LOCALAPPDATA%\DocShot`, without asking for an administrator.
- If WebView2 is missing, it downloads it from Microsoft. Windows 11 already has it.
- Running a newer one over an older one updates it, closing DocShot first. Raise `version` in `tauri.conf.json` each time.
- Uninstall from Settings > Apps. Settings are kept unless you tick the box to delete them.
- As it isn't signed, Windows may say it protected your PC: choose **More info**, then **Run anyway**.

## Use it

DocShot lives in the system tray. Click its icon for a screenshot, or right-click for the menu.

| Key | Does |
| --- | --- |
| PrtScn | Choose a region; it is copied when you let go |
| Shift+PrtScn | Choose a region and keep it open to draw on |
| Ctrl+PrtScn | Copy the monitor the pointer is on |
| Ctrl+Shift+Alt+S | The same as PrtScn, for when another app has it |

If ShareX or Snipping Tool already has PrtScn, DocShot leaves it alone, and takes it within a few seconds of that app letting
go. Finishing a capture copies it to the clipboard, which can be turned off in settings.

DocShot itself makes no network calls. WebView2, the Microsoft engine that draws its windows, opens an encrypted connection
to Microsoft shortly after DocShot starts. What it sends hasn't been seen; Microsoft documents
[the diagnostic data it collects](https://learn.microsoft.com/microsoft-edge/webview2/concepts/data-privacy).

`docshot.exe --capture` asks a running DocShot for a screenshot. `--capture=edit` and `--capture=monitor` match the keys
above.

### Settings and shortcuts

Right-click the tray icon and choose **Settings**. **Start with Windows** is there, off to begin with; it agrees with
Task Manager's own list. Every shortcut can be changed, removed or put back: for taking a
screenshot, on the capture screen and on the card.

- A shortcut that something else in DocShot uses is moved only if you say so.
- Ones that Windows needs are refused, and so are plain letters for taking a screenshot, as those would stop working in every
  other app. Ones that would only be awkward, such as Ctrl+Q, are allowed after a warning.
- If another app has a shortcut, settings says so.
- The card can use a key by itself, such as C. The app in use still has the keyboard then, so DocShot takes such a key only
  for four seconds after the pointer moves over the card.
- **Give the card the keyboard after a screenshot** makes the card's shortcuts work at once, without pointing at it. The
  keyboard goes back to the app in use when the card goes. It is off to begin with, so pasting straight away still works.
- Esc and the arrow keys on the capture screen can't be changed, so there is always a way out.

The theme can be light, dark or the same as Windows, and the accent any colour. Both apply everywhere at once.

After a capture, a card shows icons for what to do with it; pointing at one says what it does and its shortcut. Copying or saving
from the card closes it.

## Work on it

| Command | Does |
| --- | --- |
| `npm run dev` | The capture screen in a browser, on a made-up desktop: <http://localhost:1420/overlay.html>, then F8 |
| `npx tauri dev` | The real app, reloading as you change it |
| `npm test`, `npm run typecheck` | Tests the rules, checks types |
| `cargo test` in `src-tauri` | Tests the Windows side |
| `node scripts/quiet-css.mjs` | Regenerates the design tokens from the Mac app's |

- `src/core/`: capture rules and geometry, with no drawing or DOM
- `src/core/keys.ts`: every shortcut, and what may clash with what
- `src/settings-page.ts`: the settings window
- `src/render.ts`: draws marks, for the capture screen and the finished picture
- `src/capture-screen.ts`, `src/toolbar.ts`, `src/colour-picker.ts`: the capture screen
- `src/app.ts`: ties a capture to what happens after it
- `src/card-stack.ts`, `src/preview-card.ts`, `src/cards-page.ts`, `src/pin-page.ts`: the cards and pins
- `src/host.ts`: what DocShot needs from the system. `tauri-host.ts` is the app's version, `demo-host.ts` the browser's
- `src-tauri/src/`: screen capture, clipboard, shortcuts, tray and windows

Set `DOCSHOT_LOG=1` before starting it from a terminal to see how long each capture takes. The release build
only writes it when its output goes to a file.

## Known gaps

- Not tried: monitors at different scaling, HDR, and protected video, which Windows shows as black.
- The pointer isn't included in captures.
- It doesn't look for updates.
- With Windows clipboard history on, a screenshot copied before it was redacted can stay under Win+V. Redact before finishing,
  or delete the old copy there.
- No automated test covers how marks are drawn, including that blur and pixelate never show what a redaction under them hides.
  That was checked by hand in a browser and in the app.
- Edit reopens the capture screen. A separate editor window comes later.
- It uses about 180 MB when started and about 420 MB after a few captures. That needs bringing down.
