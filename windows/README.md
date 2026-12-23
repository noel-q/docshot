# DocShot for Windows

In development. The capture screen runs; the app round it (shortcut, screen capture, clipboard, preview) doesn't exist
yet. Plans: [capture workflow](../docs/WINDOWS_CAPTURE_WORKFLOW.md) and
[PR 19](https://github.com/noel-q/docshot/pull/19).

```powershell
npm install
npm run dev
```

Then open <http://localhost:1420/overlay.html> to try the capture screen on a made-up desktop. Add `?keep` to keep the
region open after selecting it.

| Command | Does |
| --- | --- |
| `npm test` | Tests the capture rules |
| `npm run typecheck` | Checks types |
| `npm run build` | Builds the web part |
| `node scripts/quiet-css.mjs` | Regenerates the design tokens from the Mac app's |

- `src/core/`: capture rules and geometry, with no drawing or DOM
- `src/render.ts`: draws marks, shared by the capture screen, export and later the editor
- `src/host.ts`: what the capture screen needs from the app round it
