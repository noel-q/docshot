using System.Windows.Input;
using DocShot.Core;
using DocShot.Desktop;

namespace DocShot.Ui;

/// <summary>Names keys by what they type without Shift, whatever the keyboard layout.</summary>
internal static class KeyNames
{
    private static readonly (string Name, Key Key)[] Named =
    [
        ("Escape", Key.Escape), ("Enter", Key.Enter), ("Tab", Key.Tab), (" ", Key.Space), ("Delete", Key.Delete), ("Backspace", Key.Back), ("Insert", Key.Insert),
        ("ArrowLeft", Key.Left), ("ArrowRight", Key.Right), ("ArrowUp", Key.Up), ("ArrowDown", Key.Down),
        ("Home", Key.Home), ("End", Key.End), ("PageUp", Key.PageUp), ("PageDown", Key.PageDown), ("PrintScreen", Key.Snapshot), ("Pause", Key.Pause), ("ScrollLock", Key.Scroll),
    ];

    public static Key KeyOf(KeyEventArgs e) => e.Key == Key.System ? e.SystemKey : e.Key;

    /// <summary>Shift, Ctrl and the like, which are only ever part of a shortcut.</summary>
    public static bool IsHeldKey(Key key) => key is Key.LeftShift or Key.RightShift or Key.LeftCtrl or Key.RightCtrl or Key.LeftAlt or Key.RightAlt or Key.LWin or Key.RWin;

    public static string Of(KeyEventArgs e)
    {
        var key = KeyOf(e);
        foreach (var (name, k) in Named) if (k == key) return name;
        if (key is >= Key.F1 and <= Key.F24) return key.ToString();
        if (IsHeldKey(key)) return key is Key.LeftAlt or Key.RightAlt ? "Alt" : key.ToString();
        // Some keyboards have > on a key of its own, above <. Everywhere else it is above the full stop.
        if (Keyboard.Modifiers.HasFlag(ModifierKeys.Shift) && Typed(key, true) is { } above && above is ">" or "<") return Typed(key, true) == ">" ? "." : ",";
        return Typed(key, false) ?? key.ToString();
    }

    private static unsafe string? Typed(Key key, bool shift)
    {
        var code = (uint)KeyInterop.VirtualKeyFromKey(key);
        var state = stackalloc byte[256];
        if (shift) state[0x10] = 0x80;
        var text = stackalloc char[8];
        // The last flag leaves accents someone is part way through typing alone.
        return Native.ToUnicode(code, Native.MapVirtualKeyW(code, 0), state, text, 8, 4) != 0 && !char.IsControl(text[0]) ? char.ToLowerInvariant(text[0]).ToString() : null;
    }

    /// <summary>Windows' own number for a key. Null when this keyboard hasn't got it.</summary>
    public static uint? CodeOf(string name)
    {
        foreach (var (n, k) in Named) if (n == name) return (uint)KeyInterop.VirtualKeyFromKey(k);
        if (name.Length > 1) return Enum.TryParse<Key>(name, out var f) && f is >= Key.F1 and <= Key.F24 ? (uint)KeyInterop.VirtualKeyFromKey(f) : null;
        var code = Native.VkKeyScanW(name[0]);
        // The high part says what else has to be held. A key that needs Shift for this isn't the one that was meant.
        return code == -1 || code >> 8 != 0 ? null : (uint)(code & 0xff);
    }
}
