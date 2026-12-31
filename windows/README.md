# DocShot for Windows, in C#

The same app as the Tauri version on `windows/capture-workflow`, rebuilt in C# and WPF so the two can be compared. It has
the same features, look, usual keys and rules, and also lets every shortcut be changed. [The comparison](../docs/WINDOWS_CSHARP_COMPARISON.md) has the measurements.

In development, for the two of us to use and test. Builds aren't signed.

## Build and run

You need the [.NET 10 SDK](https://dotnet.microsoft.com/download).

```powershell
dotnet run --project DocShot -c Release
```

DocShot lives in the system tray. Click its icon for a screenshot, or right-click for the menu.

| Key | Does |
| --- | --- |
| PrtScn | Choose a region; it is copied when you let go |
| Shift+PrtScn | Choose a region and keep it open to draw on |
| Ctrl+PrtScn | Copy the monitor the pointer is on |
| Ctrl+Shift+Alt+S | The same as PrtScn, for when another app has it |

If ShareX or Snipping Tool already has PrtScn, DocShot leaves it alone, and takes it within a few seconds of that app letting
go. Finishing a capture copies it to the clipboard, which can be turned off in settings. DocShot makes no network calls.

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

`DocShotCs.exe --capture` asks a running DocShot for a screenshot. `--capture=edit` and `--capture=monitor` match the keys
above.

It has its own name, folder and settings, so it can be installed beside the Tauri version. Run one at a time, as only one can
have the shortcuts.

### Make the installer

You also need [NSIS](https://nsis.sourceforge.io). It uses Tauri's copy if there is one.

```powershell
powershell -ExecutionPolicy Bypass -File installer\build.ps1
```

This makes `dist/DocShotCs_<version>_x64-setup.exe`. It includes .NET, so nothing is downloaded.

- It installs for the current user, in `%LOCALAPPDATA%\Programs\DocShotCs`, without asking for an administrator.
- Running a newer one over an older one updates it, closing DocShot first. Raise `Version` in `DocShot.csproj` each time.
- Uninstall from Settings > Apps. Settings are kept.
- As it isn't signed, Windows may say it protected your PC: choose **More info**, then **Run anyway**.

The theme can be light, dark or the same as Windows, and the accent any colour. Both apply everywhere at once.

After a capture, a card shows icons for what to do with it; pointing at one says what it does and its shortcut. Copying or saving
from the card closes it.

## Work on it

`dotnet run --project Tests` runs the tests. They cover the capture rules, shortcuts and their clashes, and that blur and pixelate never show what a
redaction under them hides.

- `DocShot/Core/`: capture rules and geometry, with no drawing or windows
- `DocShot/Painter.cs`, `DocShot/TextPainter.cs`: draw marks, for the capture screen and the finished picture. They use Skia,
  the drawing library in the Tauri version's browser engine, so the two match
- `DocShot/Core/Keys.cs`: every shortcut, and what may clash with what
- `DocShot/Ui/`: the capture screen, toolbar, colour picker, settings, cards and pins
- `DocShot/Desktop/`: screen capture, clipboard, shortcuts, tray and window handling
- `DocShot/App.cs`: ties a capture to what happens after it

Set `DOCSHOT_LOG=1` to see how long each capture takes. It is only written when error output goes to a file.

## Known gaps

- Not tried: monitors at different scaling, HDR, and protected video, which Windows shows as black.
- The pointer isn't included in captures.
- Edit reopens the capture screen. A separate editor window comes later.
- It doesn't look for updates.
- With Windows clipboard history on, a screenshot copied before it was redacted can stay under Win+V. Redact before finishing,
  or delete the old copy there.
- A line that mixes left-to-right and right-to-left writing, such as English and Arabic, can come out in the wrong order.
- Turning a mark shows an ordinary hand pointer, as WPF has no grabbing one.
