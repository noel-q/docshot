# DocShot for Windows

In development. Capturing, drawing and the card afterwards run in a browser on a made-up desktop. The desktop app round
them (global shortcut, real screen capture, separate windows) doesn't exist yet. Plans: [capture workflow](../docs/WINDOWS_CAPTURE_WORKFLOW.md) and
[PR 19](https://github.com/noel-q/docshot/pull/19).

```powershell
npm install
npm run dev
```

Then open <http://localhost:1420/overlay.html> and press F8. Copy and Save are real, so they
use your clipboard and Downloads folder.

| Command | Does |
| --- | --- |
| `npm test` | Tests the capture rules |
| `npm run typecheck` | Checks types |
| `npm run build` | Builds the web part |
| `node scripts/quiet-css.mjs` | Regenerates the design tokens from the Mac app's |

- `src/core/`: capture rules and geometry, with no drawing or DOM
- `src/render.ts`: draws marks, shared by the capture screen, export and later the editor
- `src/capture-screen.ts`, `src/toolbar.ts`, `src/colour-picker.ts`: the capture screen
- `src/app.ts`, `src/preview-card.ts`, `src/pin.ts`: what happens after a capture
- `src/host.ts`: what DocShot needs from the system. `src/demo-host.ts` is the browser's version
