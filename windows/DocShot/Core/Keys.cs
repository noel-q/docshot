using System.Text.Json.Nodes;

namespace DocShot.Core;

/// <summary>Everything a shortcut can be set for.</summary>
public enum Command
{
    TakeRegion, TakeAndDraw, TakeMonitor, TakeRegionToo,
    Region, Select, Rectangle, Ellipse, Arrow, Line, Pen, Text, Step, Highlight, Redact, Blur, Pixelate, Eyedropper,
    Copy, Save, Pin, Finish, WholeDesktop, WholeMonitor,
    Undo, Redo, BringBack, Delete, Bigger, Smaller, TextBigger, TextSmaller,
    CardCopy, CardEdit, CardPin, CardSave, CardAgain, CardClose,
}

/// <summary>Where a shortcut works: in any app, on the capture screen, or with the pointer on a card.</summary>
public enum Scope { Anywhere, Capture, Card }

/// <summary>A key with what is held down. Keys go by what they type without Shift, or by name, such as Escape and F5.</summary>
public readonly record struct Chord(bool Ctrl, bool Shift, bool Alt, string Key)
{
    private static readonly (string Key, string Shown)[] Names =
    [
        ("Escape", "Esc"), ("Delete", "Del"), ("PrintScreen", "PrtScn"), (" ", "Space"), ("ArrowLeft", "Left"), ("ArrowRight", "Right"), ("ArrowUp", "Up"), ("ArrowDown", "Down"),
        ("PageUp", "Page Up"), ("PageDown", "Page Down"), ("ScrollLock", "Scroll Lock"),
    ];
    private static bool HasName(string key) => Array.Exists(Names, n => n.Key == key);
    /// <summary>The other keys with names that DocShot can use.</summary>
    private static readonly HashSet<string> Named = ["Enter", "Tab", "Backspace", "Insert", "Home", "End", "Pause"];

    public bool IsFunctionKey => Key.Length is 2 or 3 && Key[0] == 'F' && int.TryParse(Key.AsSpan(1), out var n) && n is >= 1 and <= 24;
    public bool IsArrow => Key.StartsWith("Arrow", StringComparison.Ordinal);

    /// <summary>Whether someone presses this in the middle of ordinary typing.</summary>
    public bool Types => !Ctrl && !Alt && !IsFunctionKey && Key is not ("Escape" or "PrintScreen" or "Pause" or "ScrollLock" or "Insert");

    /// <summary>Whether it is a key DocShot knows, and not only something held down.</summary>
    public bool IsKnown => Key.Length == 1 ? !char.IsControl(Key[0]) : IsFunctionKey || Named.Contains(Key) || HasName(Key);

    public static Chord Of(string key, Mods mods = default) => new(mods.Ctrl, mods.Shift, mods.Alt, key.Length == 1 ? key.ToLowerInvariant() : key);

    public override string ToString()
    {
        var key = Key;
        var name = Array.Find(Names, n => n.Key == key).Shown ?? (key.Length == 1 ? key.ToUpperInvariant() : key);
        return $"{(Ctrl ? "Ctrl+" : "")}{(Shift ? "Shift+" : "")}{(Alt ? "Alt+" : "")}{name}";
    }

    /// <summary>Reads what <c>ToString</c> writes. Null when it isn't a shortcut.</summary>
    public static Chord? Parse(string text)
    {
        bool Take(string held)
        {
            if (!text.StartsWith(held, StringComparison.OrdinalIgnoreCase) || text.Length == held.Length) return false;
            text = text[held.Length..];
            return true;
        }
        bool ctrl = Take("Ctrl+"), shift = Take("Shift+"), alt = Take("Alt+");
        var name = Array.Find(Names, n => n.Shown.Equals(text, StringComparison.OrdinalIgnoreCase)).Key;
        var chord = new Chord(ctrl, shift, alt, name ?? (text.Length == 1 ? text.ToLowerInvariant() : text));
        return chord.IsKnown ? chord : null;
    }
}

/// <summary>Why a shortcut can't be used, or shouldn't be without a second thought.</summary>
/// <param name="Blocked">It can't be used at all. Otherwise it is up to whoever is setting it.</param>
/// <param name="Other">What already has it, and would lose it.</param>
public sealed record KeyProblem(string Message, bool Blocked, Command? Other = null);

/// <summary>Which keys do what. A changed one is a new map, so nothing sees it half changed.</summary>
public sealed class Keymap
{
    public sealed record Entry(Command Command, Scope Scope, string Name, string? Default);

    /// <summary>In the order that settings lists them.</summary>
    public static readonly IReadOnlyList<Entry> All =
    [
        new(Command.TakeRegion, Scope.Anywhere, "Choose a region", "PrtScn"),
        new(Command.TakeAndDraw, Scope.Anywhere, "Choose a region and draw on it", "Shift+PrtScn"),
        new(Command.TakeMonitor, Scope.Anywhere, "Copy the whole monitor", "Ctrl+PrtScn"),
        new(Command.TakeRegionToo, Scope.Anywhere, "Choose a region, second shortcut", "Ctrl+Shift+Alt+S"),

        new(Command.Region, Scope.Capture, "Region", "Tab"),
        new(Command.Select, Scope.Capture, "Select", "V"),
        new(Command.Rectangle, Scope.Capture, "Rectangle", "R"),
        new(Command.Ellipse, Scope.Capture, "Ellipse", "O"),
        new(Command.Arrow, Scope.Capture, "Arrow", "A"),
        new(Command.Line, Scope.Capture, "Line", "L"),
        new(Command.Pen, Scope.Capture, "Pen", "F"),
        new(Command.Text, Scope.Capture, "Text", "T"),
        new(Command.Step, Scope.Capture, "Step number", "N"),
        new(Command.Highlight, Scope.Capture, "Highlight", "H"),
        new(Command.Redact, Scope.Capture, "Redact", "X"),
        new(Command.Blur, Scope.Capture, "Blur", "B"),
        new(Command.Pixelate, Scope.Capture, "Pixelate", "P"),
        new(Command.Eyedropper, Scope.Capture, "Pick a colour from the screen", "I"),
        new(Command.Copy, Scope.Capture, "Finish and copy", "Ctrl+C"),
        new(Command.Save, Scope.Capture, "Finish and save", "Ctrl+S"),
        new(Command.Pin, Scope.Capture, "Finish and pin", "Ctrl+P"),
        new(Command.Finish, Scope.Capture, "Finish", "Enter"),
        new(Command.WholeDesktop, Scope.Capture, "Take every monitor", "Space"),
        new(Command.WholeMonitor, Scope.Capture, "Take this monitor", "`"),
        new(Command.Undo, Scope.Capture, "Undo", "Ctrl+Z"),
        new(Command.Redo, Scope.Capture, "Redo", "Ctrl+Y"),
        new(Command.BringBack, Scope.Capture, "Bring back the last drawings", "G"),
        new(Command.Delete, Scope.Capture, "Delete", "Del"),
        new(Command.Bigger, Scope.Capture, "Thicker or stronger", "]"),
        new(Command.Smaller, Scope.Capture, "Thinner or weaker", "["),
        new(Command.TextBigger, Scope.Capture, "Bigger text", "Ctrl+."),
        new(Command.TextSmaller, Scope.Capture, "Smaller text", "Ctrl+,"),

        new(Command.CardCopy, Scope.Card, "Copy", "Ctrl+C"),
        new(Command.CardEdit, Scope.Card, "Edit", "Ctrl+E"),
        new(Command.CardPin, Scope.Card, "Pin", "Ctrl+P"),
        new(Command.CardSave, Scope.Card, "Save", "Ctrl+S"),
        new(Command.CardAgain, Scope.Card, "Recapture", "Ctrl+R"),
        new(Command.CardClose, Scope.Card, "Close", "Esc"),
    ];

    /// <summary>Second keys for the same thing. They give way to anything they are set for.</summary>
    private static readonly (Chord Chord, Command Command)[] Spare =
    [
        (Chord.Of("e"), Command.Ellipse), (Chord.Of("z", new(true, true)), Command.Redo), (Chord.Of("Backspace"), Command.Delete),
    ];

    /// <summary>Windows keeps these for itself, or people rely on them too much to lose them.</summary>
    private static readonly string[] Windows = ["Alt+Tab", "Shift+Alt+Tab", "Alt+F4", "Alt+Esc", "Alt+Space", "Ctrl+Esc", "Ctrl+Shift+Esc", "Ctrl+Alt+Del", "Alt+Enter"];

    public static readonly Keymap Default = new(All.ToDictionary(e => e.Command, e => e.Default is null ? null : Chord.Parse(e.Default)));

    private readonly Dictionary<Command, Chord?> chords;
    private Keymap(Dictionary<Command, Chord?> chords) => this.chords = chords;

    public Chord? this[Command c] => chords[c];
    /// <summary>The shortcut as people read it, or nothing when there isn't one.</summary>
    public string Label(Command c) => chords[c]?.ToString() ?? "";
    /// <summary>The name of a button with its shortcut, for its tooltip.</summary>
    public string Titled(string name, Command c) => chords[c] is { } k ? $"{name} ({k})" : name;

    public static Entry About(Command c) => All.First(e => e.Command == c);
    public static IEnumerable<Entry> In(Scope scope) => All.Where(e => e.Scope == scope);
    public bool IsDefault(Command c) => chords[c] == Default.chords[c];

    /// <summary>
    /// The capture screen covers the cards, so those two can share keys. A shortcut that works anywhere is taken before
    /// either of them would see it.
    /// </summary>
    private static bool Meet(Scope a, Scope b) => a == b || a == Scope.Anywhere || b == Scope.Anywhere;

    private Command? Owner(Chord chord, Command except)
    {
        var scope = About(except).Scope;
        foreach (var e in All) if (e.Command != except && chords[e.Command] == chord && Meet(e.Scope, scope)) return e.Command;
        return null;
    }

    /// <summary>What a press does on the capture screen or a card.</summary>
    public Command? Find(Scope scope, Chord chord)
    {
        Command? Exactly(Chord k)
        {
            foreach (var e in In(scope)) if (chords[e.Command] == k) return e.Command;
            foreach (var (spare, command) in Spare) if (spare == k && About(command).Scope == scope && chords[command] is not null) return command;
            return null;
        }
        // Shift changes nothing unless a shortcut asks for it, so Caps Lock habits and Ctrl+Shift+> still work.
        return Exactly(chord) ?? (chord.Shift ? Exactly(chord with { Shift = false }) : null);
    }

    /// <summary>What stands in the way of using a shortcut. Null when nothing does.</summary>
    public KeyProblem? Check(Command command, Chord chord)
    {
        var scope = About(command).Scope;
        if (!chord.IsKnown) return new("DocShot can’t use that key.", true);
        if (Windows.Contains(chord.ToString())) return new($"Windows uses {chord} itself.", true);
        if (scope == Scope.Capture)
        {
            if (chord.Key == "Escape") return new("Esc always goes back a step on the capture screen.", true);
            if (chord.IsArrow && !chord.Ctrl && !chord.Alt) return new("The arrow keys always nudge what is selected.", true);
        }
        else if (chord.Key == "F12" && chord is { Ctrl: false, Shift: false, Alt: false }) return new("Windows keeps F12 for itself.", true);
        if (scope == Scope.Anywhere && (chord.Types || chord.Key == "Escape"))
            return new($"{chord} would stop working in every other app. Add Ctrl or Alt to it.", true);
        if (Owner(chord, command) is { } other) return new($"{chord} is already used for “{About(other).Name}”{Where(About(other).Scope, scope)}.", false, other);
        if (scope == Scope.Anywhere && chord.Key is not ("PrintScreen" or "Pause" or "ScrollLock") && (chord.IsFunctionKey ? !chord.Ctrl && !chord.Alt : !(chord.Ctrl && chord.Alt) && !(chord.Shift && (chord.Ctrl || chord.Alt))))
            return new($"{chord} would stop working in every other app while DocShot is running.", false);
        return null;
    }

    private static string Where(Scope other, Scope here) => other == here ? "" : other switch
    {
        Scope.Anywhere => ", which works everywhere", Scope.Capture => " on the capture screen", _ => " on the card",
    };

    /// <summary>The map with one shortcut changed. Whatever had it goes without, unless it is asked for something not allowed.</summary>
    public Keymap With(Command command, Chord? chord)
    {
        var next = new Dictionary<Command, Chord?>(chords);
        if (chord is { } k)
        {
            if (Check(command, k) is { Blocked: true }) return this;
            var scope = About(command).Scope;
            foreach (var e in All) if (e.Command != command && next[e.Command] == k && Meet(e.Scope, scope)) next[e.Command] = null;
        }
        next[command] = chord;
        return new(next);
    }

    /// <summary>Only what was changed is saved, so better defaults later still reach everyone else.</summary>
    public JsonObject Write()
    {
        var saved = new JsonObject();
        foreach (var e in All) if (!IsDefault(e.Command)) saved[NameOf(e.Command)] = Label(e.Command);
        return saved;
    }

    private static string NameOf(Command c) => char.ToLowerInvariant(c.ToString()[0]) + c.ToString()[1..];

    /// <summary>Anything damaged or not allowed keeps its default. A key saved for two things goes to the one that was changed.</summary>
    public static Keymap Read(JsonNode? saved)
    {
        if (saved is not JsonObject from) return Default;
        var changed = new Dictionary<Command, Chord?>();
        foreach (var e in All)
        {
            if (from[NameOf(e.Command)] is not JsonValue v || !v.TryGetValue(out string? text)) continue;
            if (text == "") changed[e.Command] = null;
            else if (Chord.Parse(text) is { } chord && Default.Check(e.Command, chord) is not { Blocked: true }) changed[e.Command] = chord;
        }
        // Cleared first, or two that swapped keys would take them off each other.
        var map = new Keymap(All.ToDictionary(e => e.Command, e => changed.ContainsKey(e.Command) ? null : Default.chords[e.Command]));
        foreach (var (command, chord) in changed) if (chord is { } k && !changed.Keys.Any(c => map.chords[c] == k && Meet(About(c).Scope, About(command).Scope))) map = map.With(command, k);
        return map;
    }
}
