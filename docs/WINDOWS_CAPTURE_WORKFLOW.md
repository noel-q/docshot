# Windows capture workflow: research, feature list and plan

**For:** the two of us deciding what DocShot for Windows should feel like, and what comes back to the Mac.
**Status:** agreed, 23 December 2026. The overlay test has passed. Steps 1 to 3 of section 6 are built on
`windows/capture-workflow`; see [the Windows README](../windows/README.md) for how to run it and what is missing.
A Mac version is written on a branch of its own but has never been built. Its `docs/MAC_CAPTURE_WORKFLOW.md` lists what it
covers. The Mac columns and section 3 below describe `main` before that branch.
**Reads with:** `docs/WINDOWS_TAURI_PLAN.md` ([PR 19](https://github.com/noel-q/docshot/pull/19)). That plan covers
frameworks, recording, clipboard and release. This one covers what it leaves open: the moment between
pressing the key and having the screenshot. Section 5 lists where the two disagree.

## 1. The short version

- The thing to copy from ShareX is **marking up on the frozen screen, before or instead of opening an editor**.
  Neither the Mac app nor PR 19 has this.
- ShareX draws first and selects second. Lightshot selects first and draws second. **DocShot should allow both**,
  which neither does with its default settings.
- Different keys should finish differently: one copies straight away, one opens the editor.
- This makes the overlay the most demanding part of the app, so it should be tested before anything else is built.

## 2. How the reference apps work

### ShareX 22.5 (read from its source at tag `v22.5.0`)

ShareX rebuilt its capture screen in version 22, so older guides describe a different interface.

**What happens on the key press**

1. The screen is captured once and shown frozen, full screen, across all monitors.
2. A toolbar appears at the top centre of the active monitor. It can be dragged, resized or hidden (Ctrl+H).
3. The region tool is already active: crosshair, magnifier, cursor position and pixel colour.
4. Windows, and controls inside them, highlight on hover.
5. **Drag** for a region or **click** for the highlighted window. With Quick capture on (the default), letting go
   finishes the capture.
6. To mark up first, press a tool key and draw anywhere on the frozen screen, then press Tab to return to the
   region tool and select. The marks are included.
7. The chosen after-capture actions run, and a preview appears bottom right.

With Quick capture off, the region stays adjustable with handles, and Enter or a double-click finishes.

**Keys during capture**

| Key | Does |
| --- | --- |
| Shift while dragging | Square region |
| Ctrl while dragging | Moves the region instead of resizing it |
| Arrow keys, with Shift | Move the cursor 1 px, or 10 px |
| Space | Capture everything |
| `` ` `` | Capture the active monitor |
| Enter | Finish with the current region |
| Delete | Remove the region |
| Mouse wheel, with Ctrl | Resize the magnifier, or zoom it |
| Right-click | Delete the mark under the cursor; on empty space, cancel |
| Esc | Drop the current mark or selection, then cancel |

**Tool keys** (all can be changed)

| Key | Tool | Key | Tool | Key | Tool |
| --- | --- | --- | --- | --- | --- |
| V | Select | N | Numbered step | W | Smart eraser |
| R | Rectangle | O | Speech balloon | M | Magnify |
| E | Ellipse | H | Highlight | S | Spotlight |
| A | Arrow | B | Blur | I | Insert image |
| L | Line | P | Pixelate | D | Clone |
| F | Freehand | C | Crop (editor only) | J | Emoji |
| T | Text | U | Cut out (editor only) | K | Cursor stamp |

**After the capture.** Each shortcut can have its own list of actions: copy, save, annotate, pin to screen, OCR and
others. The preview fades after a few seconds, shows buttons on hover, and can be dragged into another app as a file.

### Lightshot 5.5

Its last Windows program file dates from July 2019. Its settings were read from an installed copy; the behaviour comes
from reviews, so check it by hand before copying details.

1. The key press dims the screen. Drag a region.
2. The region **stays open and adjustable**, with drawing tools and actions attached to its edges.
3. Pen, line, arrow, rectangle, marker, text, colour, undo.
4. Ctrl+C copies, Ctrl+S saves, Ctrl+D uploads.

**What it adds that ShareX doesn't do by default:** the tools sit next to the region, so there is little mouse travel;
you see the exact crop while drawing; and there is almost nothing to learn. It also has a "keep selection" setting,
which remembers the last region.

**What to avoid:** no blur, no text size or font, and uploads that reviews describe as open to anyone with the link.

## 3. Where the Mac app stands

Checked by reading `main` (build 7). Not run, as there was no Mac to hand.

**Tester feedback on an earlier build**

| Request | State on `main` |
| --- | --- |
| Clear icon for the select tool | Done: pointer icon |
| Single-key tools | Done: V A R O T H X C |
| Resize shapes, with handles and matching cursors | Done |
| Arrows edited by their ends, not a box | Done |
| Recolour a selected shape | Done, with the select tool active |
| Text size, fill and border | Done; the border always uses the text colour |
| Esc should not throw work away | Done: asks if there are marks |
| Drag on the first click | Done |
| Skip or speed up the discard prompt | **Part done:** Return and Esc work, but it can't be turned off |
| A shortcut that copies straight to the clipboard | **Open** |
| Several screenshots open at once | **Open** |
| Screenshot DocShot itself | **Open:** window picking skips DocShot, and an open editor triggers the prompt |

**The discard prompt is wrong when Captures is on.** It says the screenshot and marks will be discarded, but closing
the editor saves both to Captures. In that case it can simply be skipped.

## 4. Feature list

**Must** is needed before a ShareX user would switch. **Next** follows soon after. **Later** is worth having.
In the Mac column, "Has" means already there and "Bring" means worth adding.

### Capture

| Feature | From | Windows | Mac |
| --- | --- | --- | --- |
| Frozen screen on the key press | ShareX | Must | Bring: it dims the live screen today |
| Drag a region or click a window, in one action | Both | Must | Has |
| Toolbar on the capture screen, with tool keys | ShareX | Must | Bring |
| Draw first, then select | ShareX | Must | Bring |
| Select first, then adjust and draw | Lightshot | Must | Bring |
| Magnifier and pixel colour | ShareX | Must | Has (magnifier while dragging) |
| Shift for square, Ctrl to move, arrow keys to nudge | ShareX | Must | Bring |
| Right-click to delete a mark or cancel | ShareX | Must | Bring |
| Active monitor and full-screen capture | ShareX | Must | Bring |
| Repeat the last region | Both | Next | Bring |
| Pick controls inside windows | ShareX | Next | Later |
| Capture after a delay (menus, tooltips) | ShareX | Next | Bring |
| Scrolling capture | ShareX | Later | In the backlog |

### Finishing

| Feature | From | Windows | Mac |
| --- | --- | --- | --- |
| Separate shortcuts for "copy now" and "open editor" | ShareX | Must | Bring |
| Preview bottom right, which never blocks the next capture | ShareX | Must | Bring: it blocks today |
| Ctrl+C, Ctrl+S and Enter from the capture screen | Lightshot | Must | Bring |
| Several previews and editors at once | Mac's own tool | Must | Bring |
| Preview fades on its own, time adjustable | ShareX | Must | Bring |
| Drag the preview into another app | ShareX | Next | Bring |
| Choose what each shortcut does afterwards | ShareX | Next | Later |
| Pin to screen | ShareX | Must | Has (Float) |
| Recapture: choose the region again on the same frozen screen, with every mark still editable | New | Must | Bring |
| Bring the last drawings onto a new capture | New | Must | Later |
| Automatic copying can be turned off | ShareX | Must | Not needed: it only copies when asked |

### Marking up

| Feature | From | Windows | Mac |
| --- | --- | --- | --- |
| Arrow, rectangle, ellipse, text, highlight, solid redaction | Both | Must | Has |
| Move, resize, recolour; arrow end handles | ShareX | Must | Has |
| Line and freehand pen | Both | Must | Bring |
| Blur and pixelate | ShareX | Must | Bring |
| Numbered steps | ShareX | Must | Bring: ideal for documentation |
| Any colour, and an eyedropper for the screen | ShareX | Must | Bring |
| Line type, border, fill with opacity, corners, shadow, arrowheads | ShareX, Mac | Must | Bring |
| Text bold, italic, fill and border colour | ShareX, Mac | Must | Bring what's missing |
| Nudge with arrow keys, duplicate | ShareX | Next | Bring |
| Remember the last colour and options | ShareX | Must | Bring |
| Spotlight, magnified callout, speech balloon | ShareX | Later | Later |

Solid redaction stays the default for hiding things, because blurred or pixelated text can sometimes be recovered.
The blur tools should say so.

### Left out on purpose

Uploading, link shortening, image effects, the photo and pixel editors, emoji, and the converters and other utilities.
They are what makes ShareX feel heavy, and uploading breaks DocShot's local-only promise.

## 5. The proposed Windows workflow

| Press | Get |
| --- | --- |
| PrtScn | Capture screen; finishing copies, and a preview appears |
| Shift+PrtScn | Capture screen; finishing opens the editor |
| Ctrl+PrtScn | Active monitor, copied straight away |

On the capture screen:

- **Quick path:** drag and let go. Done. Same as ShareX.
- **Draw first:** press a tool key, draw, press Tab, drag the region.
- **Select first:** hold Alt while letting go, or turn on "Keep the region open" in settings. Handles and the toolbar
  attach to the region, as in Lightshot. Enter finishes.

Tool keys follow the Mac app, with E also working for ellipse and B and P for blur and pixelate.

PrtScn is only taken if it is free. If Snipping Tool or ShareX already has it, DocShot says so and offers another key.

### Where this differs from PR 19

| Topic | PR 19 | This proposal | Why |
| --- | --- | --- | --- |
| Target | Same as Mac 1.2, feature for feature | Same features, plus this capture screen, which the Mac then adopts | Matching today's Mac app would not win over a ShareX user |
| First public build | April 2027, everything at once | Private screenshot-only builds for the two of us first | Daily use is the only real test of feel. The public release can still wait |
| Default key | Ctrl+Shift+Alt+S | PrtScn when free | It is the key Windows users already press |
| If the overlay test fails | Draw the overlay natively, keep web views for the editor | Change framework | See below |
| Clipboard rule | Nothing copied until you choose Copy | The PrtScn shortcut counts as choosing Copy | It should be stated in settings and the first-run guide |

### Framework: Tauri, if it passes one test first

**Result, 23 December:** the web view engine passed at about 50 to 60 ms, against 47 ms for native. Tauri stays. Mixed
scaling is still untested. Figures: [overlay speed test](WINDOWS_OVERLAY_TEST.md).

Tauri stays the plan. The risk has grown, though: the capture screen now holds the whole drawing canvas. PR 19's
fallback, a native overlay beside a web editor, would mean **building and maintaining every drawing tool twice**.
ShareX avoids that by using one editor component in both places, and DocShot should too.

So the first piece of work is a throwaway test on a real two-monitor PC, with this pass mark:

1. Key press to frozen screen in under 250 ms (PR 19's figure), with no white flash.
2. Drawing a freehand line keeps up with the mouse.
3. A region dragged across both monitors comes out pixel exact, including at mixed scaling.
4. Memory while idle is measured and acceptable.

Run the same checks on the July C# version for comparison. It still builds, and its 117 tests pass on a second PC with
.NET 10 (run 23 December). Its overlay code already does "select first, then draw" with the basic tools, though that was
read in the code and not tried on screen. **If Tauri fails, go back to C#** rather than splitting the drawing code. ShareX 22 shows
that .NET can do this well.

ShareX is GPL v3 and DocShot has no licence file. Copy behaviour, never code or icons.

## 6. Order of work

| Step | What | Done when |
| --- | --- | --- |
| 0. Agree | Settle section 7; choose who builds what | Decisions are written into PR 19 |
| 1. Overlay test | The four checks above, Tauri against C# | Framework confirmed with numbers |
| 2. Quick path | Tray, PrtScn, frozen screen, window and region, copy, preview | It can replace plain PrtScn for a day |
| 3. Capture-screen tools | Toolbar, tool keys, draw first, select first, undo | A marked-up screenshot never needs the editor |
| 4. Editor | Same drawing component in a window, several at once, save | It can replace ShareX for a week |
| 5. Rejoin PR 19 | Settings, themes, recording, clipboard, installer | As PR 19 |

Steps 2 to 4 each end with a build we both use.

**On the Mac.** This was the suggested order, each as its own issue and pull request. All five are now written together on
the Mac branch, which needs a first build on a Mac before any of it is reviewed:

1. Skip the discard prompt when Captures is keeping the screenshot. Small.
2. A "capture and copy" shortcut. Small.
3. A new capture no longer closes the open preview or editor. Medium, as both are single shared windows today.
4. Line, pen, numbered steps, blur and pixelate. Medium.
5. Tools on the capture screen. Large; wait until Windows has proved the design. R refreshes the colours there today, so
   that key would have to move.

Mac 1.2 is already in progress in the same code, so check with the maintainer how the two fit together.

## 7. Decisions needed

| # | Question | Recommendation |
| --- | --- | --- |
| 1 | May Windows go beyond the Mac on the capture screen? | Yes, with the Mac following |
| 2 | Does the overlay test come before other Windows work? | Yes |
| 3 | If Tauri fails it, C# or two drawing canvases? | C# |
| 4 | Does PrtScn copy automatically? | Yes, stated clearly in settings |
| 5 | Who builds what? | One person on the capture screen, the other on app shell and settings |

## Sources

- [ShareX source, v22.5.0](https://github.com/ShareX/ShareX/tree/v22.5.0): `RegionCaptureWindow.axaml.cs`,
  `RegionCaptureOptions.cs`, `ToolbarCustomizationItemViewModel.cs`, `NotificationWindow.cs`
- [ShareX 22.5 summary, Neowin](https://www.neowin.net/software/sharex/)
- Lightshot: [Softpedia review](https://www.softpedia.com/reviews/windows/lightshot-review-489493.shtml),
  [The Windows Club](https://www.thewindowsclub.com/lightshot-screenshot-software-share-screenshots-online),
  [ScreenSnap review](https://www.screensnap.pro/blog/lightshot-review-windows) (sells a competing app)
