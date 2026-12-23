# Mac capture workflow: what this branch adds

**For:** whoever builds this branch first, and the maintainer deciding what to merge.
**Status:** written, never built and never run. It was written on a Windows PC with no Xcode, so no compiler, test
or person has tried any of it. Expect some compile errors.
**Reads with:** `docs/WINDOWS_CAPTURE_WORKFLOW.md` on `windows/capture-workflow`, which this follows.

## What changed

### Marks and options

| Feature | How it works |
| --- | --- |
| New marks | Line (L), pen (F), numbered steps (N), blur (B), pixelate (P). E also selects the ellipse |
| Shapes | Outline, filled, or an outline with a second colour inside, with fill opacity and corner radius |
| Lines | Thickness 1 to 40; solid, dashed, dotted, or dash and dot; arrowheads at one end, both ends, or open |
| Text | Sizes 10 to 120, bold, italic, fill, and a border in any colour. Double-click opens text again |
| Shadow | On everything except highlights, redaction, blur and pixelate |
| Any colour | Shade square, hue, hex code, or picked from the screen (I) |
| Rotation | A handle above boxes and text. Shift turns in steps of 15 degrees |
| The mark just drawn | Stays selected. Drag its handles or edge to adjust it, or press elsewhere to draw the next |
| Keys | `[` and `]` for size, Cmd+Shift+> and < for text size, arrow keys to nudge (Shift for 10) |

Solid redaction is still the default for secrets. Blur and pixelate say so in their tooltips. A redaction always covers a
blur, and a blur next to one never shows what it hides.

### The capture screen

The screen freezes and the tools are on it. Drag a region or click a window and it is done; or draw first, press Tab, then
choose the region; or hold Option while letting go to keep the region open and draw on it.

| Key | Does |
| --- | --- |
| Shift while dragging | Square region |
| Space or Control while dragging | Moves the region instead of resizing it |
| Arrow keys, with Shift | Nudge the region or mark by 1 or 10 pixels |
| `` ` `` | Takes the display the pointer is on |
| Space | Takes every display |
| Cmd+C, S, F, E | Copy, save, float, or open in the editor |
| G | Brings back the last drawings |
| Cmd+R | Takes the picture again. This was R, which now draws rectangles |
| Right-click | Deletes the mark under the pointer, then the region, then cancels |
| Esc | Goes back one step at a time |

### Afterwards

- **Screenshots are copied automatically.** Settings, the README and the first-run guide say so. One switch turns it off.
- **Screenshot and copy** (Ctrl+Option+Cmd+C) always copies, whatever the setting.
- **Several preview cards at once.** They stack up from the corner and never block the next capture.
- **Cards leave by themselves** after 2 to 60 seconds (8 by default) or stay until closed. A card waits until its screenshot
  is copied, saved, floating or in Captures.
- **Edit and Recapture keep every mark** and its undo history. Edit opens the editor; Recapture opens the same frozen screen.
- **Starting a capture never asks about discarding.** The editor stays open behind it. The only question left is when Edit
  would close another screenshot whose marks Captures is not keeping.

## Where this differs from Windows

| Topic | On the Mac | Why |
| --- | --- | --- |
| Clicking a window with nothing drawn | Captures that window alone, live, as today | It keeps the window whole, even if something overlaps it |
| Pin | Called Float, on Cmd+F | That is its name and key in the editor already |
| Edit from a card | Opens the editor window | The Mac's editor also has crop and export sizes |
| Text boxes | Can be resized and wrap, as today | Windows text always hugs its words |
| Colour from the screen, in the editor | Uses macOS's own magnifier | It works over any app |
| Ctrl+. and Ctrl+, for text size | Need Shift as well | Cmd+. and Cmd+, mean other things on a Mac |

## For the maintainer to decide

These change choices made on `main`, so check them before merging.

1. **Automatic copying is on by default.** The README used to promise that nothing reaches the clipboard until you choose
   Copy. If you would rather keep that promise, change the default in `CaptureSettings` and in the two `@AppStorage` lines
   that use the same key, then the README and guide text.
2. **A fourth global shortcut.** The rule was three.
3. **Options now change the mark just drawn.** Build 6 left it alone on purpose, and a test said so. That test now says the
   opposite.
4. **Escape in the editor** first lets go of the mark just drawn, then closes.
5. **The frozen screen stays in memory while a card is up**, so Recapture works. A 5K display is about 60 MB per card.

## Not done

- Repeat the last region, capture after a delay, and picking controls inside windows. They were not in this piece of work.
- Several editor windows at once. Cards can stack up, but there is still one editor.
- Text being typed over a turned text box stays level until typing ends.
- The video editor has none of the new marks. It keeps its own tools and drawing.
- A mark added in the editor is not offered by G, which only knows what was drawn on the capture screen.

## How it is put together

| File | Holds |
| --- | --- |
| `Models/MarkStyle.swift` | Every option, its limits, and which apply to which mark |
| `Models/MarkGeometry.swift` | Turning, holding, drawing and restyling marks |
| `Models/CaptureSession.swift` | Every rule of the capture screen. No views, no pixels |
| `Models/FrozenDesktop.swift` | All displays as one picture, and cutting a region out of it |
| `Editor/MarkRenderer.swift` | Draws marks for the editor, the capture screen and the export |
| `Capture/CaptureOverlayView.swift` | The capture screen's views, one set for each display |

Older saved marks open as they were: every new option is optional when read. Captures saved by this branch will not open in
build 7 if they use the new marks.

## First build on a Mac

Fix compile errors first. The new views and the rewritten `CaptureCoordinator` are the likeliest places.

```bash
swift test
xcodebuild test -project DocShot.xcodeproj -scheme DocShot -destination 'platform=macOS'
./Scripts/audit-test-parity.sh
```

On Windows, two checks ran and passed: the parity rules, using the script's own Python code, and a syntax-only parser
over every Swift file. Neither knows about types, so neither proves that it compiles.

Then try these by hand:

1. [ ] Press the shortcut: the screen freezes with no flash, and the toolbar is at the top centre.
2. [ ] The first press on the capture screen starts a drag. The pointer changes over handles.
3. [ ] Drag a region on a Retina display. The picture is sharp and exactly the region.
4. [ ] Do the same on a second display, on one with another scale, and across two displays.
5. [ ] Draw each kind of mark, then compare the capture screen, the editor and the saved PNG. They should match.
6. [ ] Blur and pixelate are the right way up and in the right place, including on a turned box.
7. [ ] Type text on the capture screen, with Shift+Return for a second line. The typed text and the mark line up.
8. [ ] Open the colour picker and the settings panel on the capture screen. Both show above it and take clicks.
9. [ ] After an automatic copy, press Cmd+V straight away. It pastes into the app you were in.
10. [ ] Point at a card and use its keys. Move away, and your own app has the keyboard again.
11. [ ] Take three screenshots quickly. The cards stack, and close in the gaps.
12. [ ] Recapture and Edit a marked-up card, then undo. Every step is still there.
13. [ ] Start a capture with the editor open. The editor is not in the picture and is still there after.
14. [ ] Swipe to another Space with the capture screen open, and unplug a display.
15. [ ] Open a capture with marks saved by build 7.
16. [ ] Record a video and mark it up. Nothing there should have changed.
17. [ ] Draw a large blur and drag it about on the biggest display. If it lags, `MarkRenderer` needs a cache.
18. [ ] Check memory with five cards up.
