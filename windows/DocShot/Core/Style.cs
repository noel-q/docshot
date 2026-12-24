using System.Text.Json;
using System.Text.Json.Nodes;

namespace DocShot.Core;

public enum Dash { Solid, Dash, Dot, DashDot }
public enum ShapeStyle { Outline, Filled, Both }
public enum Heads { End, Both, Open }
public enum StepLabels { Numbers, Letters }

/// <summary>Everything that can be set on a mark. Each mark carries all of it and uses what applies to its kind.</summary>
public sealed record Style
{
    public static readonly Style Default = new();

    /// <summary>Line and border colour, text colour, and the disc of a step.</summary>
    public string Colour { get; init; } = "#e63333";
    public double Width { get; init; } = 4;
    public Dash Dash { get; init; }
    /// <summary>Rectangles and ellipses: outlined or filled in <c>Colour</c>, or outlined in it and filled with <c>Fill</c>.</summary>
    public ShapeStyle Shape { get; init; }
    public string Fill { get; init; } = "#ffffff";
    public double FillOpacity { get; init; } = 1;
    public double Corner { get; init; }
    public bool Shadow { get; init; }
    public Heads Heads { get; init; }
    public double TextSize { get; init; } = 26;
    public bool Bold { get; init; } = true;
    public bool Italic { get; init; }
    public string? TextFill { get; init; }
    public string? TextBorder { get; init; }
    public StepLabels StepLabels { get; init; }
    /// <summary>How strongly blur and pixelate hide what is under them.</summary>
    public double Strength { get; init; } = 6;

    public double Get(NumberOption option) => option switch
    {
        NumberOption.Width => Width, NumberOption.Corner => Corner, NumberOption.TextSize => TextSize,
        NumberOption.Strength => Strength, _ => FillOpacity,
    };

    public Style With(NumberOption option, double v) => option switch
    {
        NumberOption.Width => this with { Width = v }, NumberOption.Corner => this with { Corner = v }, NumberOption.TextSize => this with { TextSize = v },
        NumberOption.Strength => this with { Strength = v }, _ => this with { FillOpacity = v },
    };

    public string? Get(ColourOption option) => option switch
    {
        ColourOption.Colour => Colour, ColourOption.Fill => Fill, ColourOption.TextFill => TextFill, _ => TextBorder,
    };

    /// <summary>Only the text's fill and border can be nothing, so clearing another colour changes nothing.</summary>
    public Style With(ColourOption option, string? v) => option switch
    {
        ColourOption.Colour => this with { Colour = v ?? Colour }, ColourOption.Fill => this with { Fill = v ?? Fill },
        ColourOption.TextFill => this with { TextFill = v }, _ => this with { TextBorder = v },
    };
}

public enum NumberOption { Width, Corner, TextSize, Strength, FillOpacity }
public enum ColourOption { Colour, Fill, TextFill, TextBorder }
public enum Option { Colour, Width, Dash, Shape, Fill, Corner, Shadow, Heads, TextSize, TextStyle, TextFill, TextBorder, StepLabels, Strength }

public static class Styles
{
    public static (double Min, double Max) Limits(NumberOption option) => option switch
    {
        NumberOption.Width => (1, 40), NumberOption.Corner => (0, 60), NumberOption.TextSize => (10, 120), NumberOption.Strength => (2, 20), _ => (0.1, 1),
    };

    /// <summary>The options for each kind of mark, in order.</summary>
    public static Option[] Options(MarkKind kind) => kind switch
    {
        MarkKind.Rectangle => [Option.Colour, Option.Shape, Option.Fill, Option.Width, Option.Dash, Option.Corner, Option.Shadow],
        MarkKind.Ellipse => [Option.Colour, Option.Shape, Option.Fill, Option.Width, Option.Dash, Option.Shadow],
        MarkKind.Arrow => [Option.Colour, Option.Width, Option.Dash, Option.Heads, Option.Shadow],
        MarkKind.Line or MarkKind.Pen => [Option.Colour, Option.Width, Option.Dash, Option.Shadow],
        MarkKind.Text => [Option.Colour, Option.TextSize, Option.TextStyle, Option.TextFill, Option.TextBorder, Option.Shadow],
        MarkKind.Step => [Option.Colour, Option.Width, Option.StepLabels, Option.Shadow],
        MarkKind.Highlight => [Option.Colour, Option.Width],
        MarkKind.Blur or MarkKind.Pixelate => [Option.Strength],
        _ => [],
    };

    /// <summary>Whether an option does anything yet. The row greys out the others, so nothing in it ever moves.</summary>
    public static bool Applies(Option option, MarkKind kind, Style style)
    {
        if (kind is not (MarkKind.Rectangle or MarkKind.Ellipse)) return true;
        if (option == Option.Fill) return style.Shape == ShapeStyle.Both;
        return style.Shape != ShapeStyle.Filled || option is not (Option.Width or Option.Dash);
    }

    /// <summary>The size that [ and ] change for each kind.</summary>
    public static NumberOption? SizeOption(MarkKind kind) => kind switch
    {
        MarkKind.Text => NumberOption.TextSize, MarkKind.Blur or MarkKind.Pixelate => NumberOption.Strength, MarkKind.Redact => null, _ => NumberOption.Width,
    };

    public static double ClampOption(NumberOption option, double v) => Math.Clamp(v, Limits(option).Min, Limits(option).Max);

    /// <summary>Word's text sizes, then tens.</summary>
    private static readonly double[] TextSizes = [10, 11, 12, 14, 16, 18, 20, 22, 24, 26, 28, 36, 48, 72, 80, 90, 100, 110, 120];

    public static double NextTextSize(double size, int direction)
    {
        foreach (var s in direction > 0 ? TextSizes : TextSizes.Reverse())
            if (direction > 0 ? s > size : s < size) return s;
        return size;
    }

    /// <summary>Reads a saved style, using the default for anything missing or damaged.</summary>
    public static Style Read(JsonNode? saved)
    {
        var from = saved as JsonObject;
        var d = Style.Default;
        T? Value<T>(string key) where T : struct => from?[key] is JsonValue v && v.TryGetValue(out T x) ? x : null;
        string? Text(string key) => from?[key] is JsonValue v && v.TryGetValue(out string? x) ? x : null;
        double Number(string key, NumberOption option) =>
            Value<double>(key) is { } v && double.IsFinite(v) ? ClampOption(option, v) : d.Get(option);
        string Tint(string key, string fallback) => Text(key) is { } c && Core.Colour.IsValid(c) ? c : fallback;
        string? Maybe(string key) => Text(key) is { } c && Core.Colour.IsValid(c) ? c : null;
        E Choice<E>(string key, E fallback) where E : struct, Enum
        {
            var text = Text(key);
            foreach (var e in Enum.GetValues<E>()) if (e.ToString().ToLowerInvariant() == text || JsonNamingPolicy.CamelCase.ConvertName(e.ToString()) == text) return e;
            return fallback;
        }
        return new()
        {
            Colour = Tint("colour", d.Colour), Width = Number("width", NumberOption.Width), Dash = Choice("dash", d.Dash), Shape = Choice("shape", d.Shape),
            Fill = Tint("fill", d.Fill), FillOpacity = Number("fillOpacity", NumberOption.FillOpacity), Corner = Number("corner", NumberOption.Corner),
            Shadow = Value<bool>("shadow") ?? d.Shadow, Heads = Choice("heads", d.Heads), TextSize = Number("textSize", NumberOption.TextSize),
            Bold = Value<bool>("bold") ?? d.Bold, Italic = Value<bool>("italic") ?? d.Italic, TextFill = Maybe("textFill"), TextBorder = Maybe("textBorder"),
            StepLabels = Choice("stepLabels", d.StepLabels), Strength = Number("strength", NumberOption.Strength),
        };
    }

    public static JsonObject Write(Style s) => new()
    {
        ["colour"] = s.Colour, ["width"] = s.Width, ["dash"] = s.Dash.ToString().ToLowerInvariant(), ["shape"] = s.Shape.ToString().ToLowerInvariant(),
        ["fill"] = s.Fill, ["fillOpacity"] = s.FillOpacity, ["corner"] = s.Corner, ["shadow"] = s.Shadow, ["heads"] = s.Heads.ToString().ToLowerInvariant(),
        ["textSize"] = s.TextSize, ["bold"] = s.Bold, ["italic"] = s.Italic, ["textFill"] = s.TextFill, ["textBorder"] = s.TextBorder,
        ["stepLabels"] = s.StepLabels.ToString().ToLowerInvariant(), ["strength"] = s.Strength,
    };
}
