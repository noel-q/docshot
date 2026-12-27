using System.Windows.Interop;
using System.Windows.Threading;
using DocShot.Core;
using DocShot.Ui;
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

/// <summary>How many of a card's keys DocShot holds. Those people type with are held for as short a time as possible.</summary>
internal enum CardKeys { None, NotTyped, All }

/// <summary>The keys DocShot answers to while other apps are in front.</summary>
internal sealed class Shortcuts
{
    private const uint AltKey = 1, CtrlKey = 2, ShiftKey = 4, NoRepeat = 0x4000;

    private readonly nint window;
    private readonly Dictionary<Command, Chord> held = [];
    private readonly DispatcherTimer retry = new() { Interval = TimeSpan.FromSeconds(5) };
    private Keymap keys = Keymap.Default;
    private CardKeys card;
    private bool paused;

    public event Action<Command>? Pressed;
    /// <summary>A shortcut started or stopped working.</summary>
    public event Action? Changed;

    public Shortcuts(SystemWindow window)
    {
        this.window = window.Handle;
        window.Message += (message, id, _) => { if (message == WM_HOTKEY && held.ContainsKey((Command)(int)id)) Pressed?.Invoke((Command)(int)id); };
        // Another app may let go of one at any time, such as when ShareX closes.
        retry.Tick += (_, _) => Hold();
        retry.Start();
    }

    public Keymap Keys { set { keys = value; Hold(); } }
    public CardKeys Card { set { if (card != value) { card = value; Hold(); } } }
    /// <summary>Lets go of everything while someone chooses a shortcut, so pressing one only chooses it.</summary>
    public bool Paused { set { paused = value; Hold(); } }

    /// <summary>Whether another app has the shortcut, so it won't work.</summary>
    public bool IsTaken(Command c) => !paused && keys[c] is not null && Keymap.About(c).Scope == Scope.Anywhere && !held.ContainsKey(c);

    /// <summary>Whether Windows would give DocShot this one now.</summary>
    public bool IsFree(Chord chord)
    {
        const int trial = 9999;
        if (held.ContainsValue(chord)) return true;
        if (!Register(trial, chord)) return false;
        UnregisterHotKey(window, trial);
        return true;
    }

    private bool Wanted(Keymap.Entry e, Chord chord) => !paused && e.Scope switch
    {
        Scope.Anywhere => true, Scope.Card => card == CardKeys.All || (card == CardKeys.NotTyped && !chord.Types), _ => false,
    };

    private bool Register(int id, Chord chord) =>
        KeyNames.CodeOf(chord.Key) is { } code && RegisterHotKey(window, id, (chord.Ctrl ? CtrlKey : 0) | (chord.Shift ? ShiftKey : 0) | (chord.Alt ? AltKey : 0) | NoRepeat, code);

    private void Hold()
    {
        var changed = false;
        foreach (var (command, chord) in held.ToList())
            if (keys[command] != chord || !Wanted(Keymap.About(command), chord)) { UnregisterHotKey(window, (int)command); held.Remove(command); changed = true; }
        foreach (var e in Keymap.All)
            if (keys[e.Command] is { } chord && !held.ContainsKey(e.Command) && Wanted(e, chord) && Register((int)e.Command, chord)) { held[e.Command] = chord; changed = true; }
        if (changed) Changed?.Invoke();
    }
}
