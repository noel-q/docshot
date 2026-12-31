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
- **The card is small and has icons only.** What each button does, with its shortcut, is in its tooltip and its spoken name.
- **Copying or saving from the card closes it.** If a save is cancelled, or anything fails, it stays and says so. An
  automatic copy, or Copy or Save on the capture screen, leaves it up for its usual time.
- **The card speaks only when it has to:** when something failed or was cancelled, or to say "Not copied" while automatic
  copying is off.
- **Cards leave by themselves** after 2 to 60 seconds (8 by default) or stay until closed. A card waits until its screenshot
  is copied, saved, floating or in Captures.
- **Edit and Recapture keep every mark** and its undo history. Edit opens the editor; Recapture opens the same frozen screen.
- **Starting a capture never asks about discarding.** The editor stays open behind it. The only question left is when Edit
  would close another screenshot whose marks Captures is not keeping.

### Look

- **Light or dark** is in Settings, under Appearance: System, Light or Dark. It changes every DocShot window, the cards and the
  capture toolbar together.
- **Custom** is a new choice beside the four themes. It takes any colour, from the usual ones, the shade square and hue bar,
  or a hex code. The themes and their colours stay as they were.
- **The accent now marks what is chosen or pointed at:** the tool in use, options, the open Settings tab and the card's
  buttons. Lists in the clipboard window and the video timeline stay neutral.
- Text on a custom accent is black or white, whichever reads better. If the colour would vanish into the window, as white
  does in light mode, edges and accent-coloured text use a neutral colour instead.

**Start at login** was already in Settings, as Open at login, so nothing was added. From reading the code, switching it off
looks undone at the next launch: `registerForLaunchAtLogin()` in `DocShotApp.swift` adds DocShot again whenever it isn't
registered. That is the same on `main` and was left alone.

### Shortcuts

Every shortcut below can be changed, removed or reset in Settings, under Shortcuts, and all of them can be reset at once:
the global ones, every key of the capture screen, and every key of a preview card. The tables above list the usual keys.
Right-clicking the menu bar icon opens the same menu as a click, and Settings was already in it, so nothing was added there.

- **A key that DocShot already uses** says what has it, and moves only if you choose "Use it here instead". The capture
  screen and the cards can share keys, because one covers the other. A global shortcut clashes with both.
- **macOS's own keys are refused:** Cmd+Tab, Cmd+Q, Cmd+Space, Cmd+Option+Esc and similar. So are plain typing keys for a
  global shortcut. One that would only be awkward, such as Cmd+E or F5, is allowed after a warning.
- **A clash with macOS or another app** shows under the shortcut in Settings. macOS often lets two apps have the same
  shortcut without saying so, so silence is no promise.
- **Always the same on the capture screen:** Esc and the arrow keys, so there is always a way out, and Space held during a
  drag.
- **Second keys give way.** E for ellipse, C for the region, Cmd+Y for redo, forward delete, and Return to copy from a card
  work until something else is set to them, or until their command has no shortcut.
- **Keys go by what they type,** using the Latin layout when the keyboard is set to another alphabet.

**Preview cards leave the keyboard alone unless you ask.** The app in use keeps it, and DocShot takes only the card's own
keys, only while the pointer is on a card. Ones with Cmd or Ctrl, function keys and Esc work the whole time. A key by itself,
such as C, is also one you type with, so it works for 4 seconds after the pointer really moves over a card, and never
because a card appeared under it.

**Give the card the keyboard after a screenshot** is in Settings, under Capture, and on the capture screen. It is off to begin
with, so pasting straight after a capture still works. When it is on:

- A new card has the keyboard at once, so all its shortcuts work without the pointer. Its edge takes the accent.
- The app you were in stays in front. It has the keyboard again when the card goes, or when you click in it.
- After Edit, that app comes forward when the editor closes. After a cancelled Recapture, the card has the keyboard again.
- With several cards up, the keys go to the one under the pointer, or else to the one with the keyboard.
- Cmd shortcuts that are not the card's only beep. Otherwise Cmd+Q would quit DocShot, not the app in front.

**The editor shares the tool and size keys** when they have no Cmd, Option or Ctrl, and the text size keys as they are.
Its own keys stay as they were: Return, Cmd+C, Cmd+S, Cmd+F, Cmd+Z, Delete, Esc and Tab. A tool set to something like Cmd+K
therefore has no key in the editor, and its tooltip shows none. One set of tool keys is simpler to remember than two.

Only changed keys are saved, and a damaged one goes back to its usual key.

## Where this differs from Windows

| Topic | On the Mac | Why |
| --- | --- | --- |
| Accent colours | Custom is a fifth choice beside the four themes | The Mac app already had themes |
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
5. **Cards take the keyboard only if asked.** On `main` the card took it as soon as it appeared, so Return copied at once. Now
   that is a setting, off by default, so you can go on typing or paste straight away. Anyone who works by keyboard alone has
   to switch it on to reach a card. If you would rather have it on, change the default in `CaptureSettings` and in the two
   `@AppStorage` lines that use the same key.
6. **Shortcuts can be removed,** the global ones too. The menu bar menu still does everything they do.
7. **The accent marks what is chosen.** Quiet's rule was a neutral selection, with the accent for one main action per view. The
   tools, options, colour rings and Settings tabs no longer follow it, in the video editor too.
8. **A custom accent isn't checked for contrast** the way the four themes are. Only what sits on it is.
9. **Closing the editor returns to the app you last used** when it was opened from a capture and no other DocShot window is
   open. Before, DocShot stayed in front.
10. **The frozen screen stays in memory while a card is up**, so Recapture works. A 5K display is about 60 MB per card.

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
| `Models/Keymap.swift`, `KeyChord.swift` | Every shortcut, what may clash with what, and when a card's keys work. No views |
| `Services/KeySettings.swift` | Saves the shortcuts, and passes the global ones to `HotkeyService` |
| `Models/ColorTheme.swift` | The themes, a custom accent and what reads on it, light or dark, and saving them. No views |
| `Models/PreviewThumbnail.swift` | The card's buttons and size, when it closes and what it says. No views |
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
10. [ ] Point at a card and press Cmd+C, then move away and press it again. The second one goes to your own app.
11. [ ] Take three screenshots quickly. The cards stack, and close in the gaps.
12. [ ] Recapture and Edit a marked-up card, then undo. Every step is still there.
13. [ ] Start a capture with the editor open. The editor is not in the picture and is still there after.
14. [ ] Swipe to another Space with the capture screen open, and unplug a display.
15. [ ] Open a capture with marks saved by build 7.
16. [ ] Record a video and mark it up. Nothing there should have changed.
17. [ ] Draw a large blur and drag it about on the biggest display. If it lags, `MarkRenderer` needs a cache.
18. [ ] Check memory with five cards up.
19. [ ] Set the card's Copy to C. It works just after you move over a card, and types a C in your app 4 seconds later.
20. [ ] Keep typing while a card appears under a still pointer. No letter goes missing.
21. [ ] Click the card's buttons while another app is in front. One click is enough.
22. [ ] Change a tool key, swap two, remove one and reset one. The capture screen, its tooltips and the editor all agree.
23. [ ] In the shortcut box, press Return, Tab, Cmd+Q, Cmd+W and a shortcut DocShot already has. Each shows up there and does
    nothing else. Esc closes the box, except for the card's Close.
24. [ ] Remove the screenshot shortcut, restart DocShot, and put it back. The menu shows it each time.
25. [ ] Switch to another app with the shortcut box open. The global shortcuts still work after.
26. [ ] Try a shortcut that macOS uses, such as Shift+Cmd+4. The box warns before it is used.
27. [ ] Repeat a few with a keyboard layout other than US, such as German or Russian.
28. [ ] Point at each card button while another app is in front. It fills with the accent, and its tooltip names it and its
    shortcut. Do the same for the tools on the capture screen. VoiceOver reads the same names.
29. [ ] Copy from a card, then save from one. Each closes. Cancel a save: the card stays, grows a line and says "Not saved".
30. [ ] Turn automatic copying off. The card says "Not copied" and is the right size from the start.
31. [ ] Change System, Light and Dark with a card, the editor and the clipboard window open. All of them change at once.
32. [ ] Choose Custom and drag through colours. Settings, an open card and the editor follow. Try white, black and yellow in
    both light and dark: the tool in use still shows, and text on the accent reads.
33. [ ] Close the picker, choose a theme, then Custom again. Your colour is still there, and after a restart too. The compact
    Settings panel and the General tab both fit, also with Rose and Lavender unlocked.
34. [ ] With the keyboard option off, click a card and type. The letters go to your app.
35. [ ] Turn the option on and take a screenshot without moving the pointer. Press the card's Copy key, then type: the letters
    go to the app you were in, which stayed in front throughout. Repeat with Save, Esc and letting the card time out.
36. [ ] With it on, click in your app while the card is up. Typing goes there and the card stays.
37. [ ] With it on, try Edit and Recapture, both finished and cancelled. Your app has the keyboard at the end.
38. [ ] With it on, press Cmd+Q and Cmd+W while a card has the keyboard. Only a beep: neither DocShot nor your app quits.
39. [ ] With it on, take two screenshots in a row. The second card has the keyboard and its keys work.
40. [ ] With it on and a floating image up, close a card that has the keyboard. It goes to your app, not to the image.
