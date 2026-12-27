using System.IO;
using System.Text.Json;
using System.Text.Json.Nodes;
using DocShot.Core;

namespace DocShot;

public sealed class Settings
{
    public const double MinCardSeconds = 2, MaxCardSeconds = 60;

    /// <summary>Finishing a capture copies it. Turned off, the Copy button does it.</summary>
    public bool CopyAutomatically { get; set; } = true;
    public bool KeepRegion { get; set; }
    /// <summary>How long the card shows once the picture is copied, saved or pinned.</summary>
    public double CardSeconds { get; set; } = 8;
    public bool CardStays { get; set; }
    public Keymap Keys { get; set; } = Keymap.Default;
    public Style Style { get; set; } = Style.Default;

    public event Action? Changed;

    /// <summary>Damaged settings are the same as none.</summary>
    public static Settings Read(string? text)
    {
        JsonObject? saved = null;
        try { saved = string.IsNullOrEmpty(text) ? null : JsonNode.Parse(text) as JsonObject; } catch (JsonException) { }
        bool Flag(string key, bool fallback) => saved?[key] is JsonValue v && v.TryGetValue(out bool on) ? on : fallback;
        var keys = Keymap.Read(saved?["keys"]);
        // An earlier version had only a switch for PrtScn.
        if (!Flag("usePrintScreen", true)) foreach (var c in new[] { Command.TakeRegion, Command.TakeAndDraw, Command.TakeMonitor }) keys = keys.With(c, null);
        return new()
        {
            CopyAutomatically = Flag("copyAutomatically", true),
            KeepRegion = Flag("keepRegion", false),
            CardSeconds = saved?["cardSeconds"] is JsonValue s && s.TryGetValue(out double n) && n is >= MinCardSeconds and <= MaxCardSeconds ? n : 8,
            CardStays = Flag("cardStays", false),
            Keys = keys,
            Style = Styles.Read(saved?["style"]),
        };
    }

    /// <summary>Where they are kept. Tests use a folder of their own.</summary>
    internal static string Folder { get; set; } = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), App.DataFolder);
    private static string FilePath => Path.Combine(Folder, "settings.json");

    public static Settings Load()
    {
        try { return Read(File.ReadAllText(FilePath)); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return new(); }
    }

    /// <summary>Saves them and tells whatever is showing them.</summary>
    public void Save()
    {
        var text = new JsonObject
        {
            ["copyAutomatically"] = CopyAutomatically, ["keepRegion"] = KeepRegion, ["cardSeconds"] = CardSeconds, ["cardStays"] = CardStays,
            ["keys"] = Keys.Write(), ["style"] = Styles.Write(Style),
        }.ToJsonString();
        try
        {
            Directory.CreateDirectory(Folder);
            File.WriteAllText(FilePath, text);
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Log.Write("settings not saved: " + e.Message); }
        Changed?.Invoke();
    }
}
