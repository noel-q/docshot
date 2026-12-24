using System.Windows.Interop;
using static DocShot.Desktop.Native;

namespace DocShot.Desktop;

/// <summary>A window nobody sees, which hears shortcuts and the tray icon, and owns what is copied.</summary>
internal sealed class SystemWindow
{
    private readonly HwndSource source = new(new HwndSourceParameters("DocShot") { WindowStyle = unchecked((int)WS_POPUP), ExtendedWindowStyle = (int)WS_EX_TOOLWINDOW, Width = 0, Height = 0 });

    public nint Handle => source.Handle;
    public event Action<int, nint, nint>? Message;

    public SystemWindow() => source.AddHook((nint window, int message, nint w, nint l, ref bool handled) => { Message?.Invoke(message, w, l); return 0; });
}

/// <summary>The keys DocShot answers to while other apps are in front.</summary>
internal sealed class Shortcuts
{
    private const uint AltKey = 1, CtrlKey = 2, ShiftKey = 4, NoRepeat = 0x4000, PrintScreen = 0x2C;
    private const int Fallback = 1, Print = 10, Card = 20;

    /// <summary>The card's keys. They belong to DocShot only while the pointer is over a card, so the app in use keeps its own.</summary>
    private static readonly (uint Modifiers, uint Key, CardAction Action)[] CardKeys =
    [
        (CtrlKey, 'C', CardAction.Copy), (CtrlKey, 'E', CardAction.Edit), (CtrlKey, 'P', CardAction.Pin),
        (CtrlKey, 'S', CardAction.Save), (CtrlKey, 'R', CardAction.Again), (0, 0x1B, CardAction.Close),
    ];
    private static readonly (uint Modifiers, CaptureMode Mode)[] PrintKeys = [(0, CaptureMode.Region), (ShiftKey, CaptureMode.Edit), (CtrlKey, CaptureMode.Monitor)];

    private readonly nint window;
    private readonly HashSet<int> held = [];

    public event Action<CaptureMode>? Capture;
    public event Action<CardAction>? CardKey;

    public Shortcuts(SystemWindow window)
    {
        this.window = window.Handle;
        window.Message += (message, id, _) =>
        {
            if (message != WM_HOTKEY) return;
            if (id == Fallback) Capture?.Invoke(CaptureMode.Region);
            else if (id >= Card) CardKey?.Invoke(CardKeys[id - Card].Action);
            else Capture?.Invoke(PrintKeys[id - Print].Mode);
        };
    }

    private bool Hold(int id, uint modifiers, uint key) => held.Contains(id) || (RegisterHotKey(window, id, modifiers | NoRepeat, key) && held.Add(id));
    private void Drop(int id) { if (held.Remove(id)) UnregisterHotKey(window, id); }

    /// <summary>Always there, because another app often owns PrtScn.</summary>
    public bool UseFallback() => Hold(Fallback, CtrlKey | ShiftKey | AltKey, 'S');

    /// <summary>Takes PrtScn if it is free. The Shift and Ctrl versions are a bonus, so losing one of those doesn't matter.</summary>
    public bool UsePrintScreen()
    {
        if (!Hold(Print, 0, PrintScreen)) return false;
        for (var i = 1; i < PrintKeys.Length; i++) Hold(Print + i, PrintKeys[i].Modifiers, PrintScreen);
        return true;
    }

    public void LeavePrintScreen() { for (var i = 0; i < PrintKeys.Length; i++) Drop(Print + i); }

    public void OverCard(bool over)
    {
        for (var i = 0; i < CardKeys.Length; i++)
            if (over) Hold(Card + i, CardKeys[i].Modifiers, CardKeys[i].Key); else Drop(Card + i);
    }
}
