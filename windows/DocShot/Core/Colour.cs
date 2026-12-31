using System.Globalization;
using System.Text.RegularExpressions;

namespace DocShot.Core;

/// <summary>Hue in degrees, saturation and value from 0 to 1.</summary>
public readonly record struct Hsv(double H, double S, double V);

/// <summary>Colours are kept as <c>#rrggbb</c>.</summary>
public static partial class Colour
{
    [GeneratedRegex("^[0-9a-f]{3}$")] private static partial Regex Short();
    [GeneratedRegex("^[0-9a-f]{6}$")] private static partial Regex Long();
    [GeneratedRegex(@"\A#[0-9a-f]{6}\z")] private static partial Regex Whole();

    public static bool IsValid(string? text) => text is not null && Whole().IsMatch(text);

    /// <summary>A colour from what someone typed, with or without the #, short or long. Null when it isn't one.</summary>
    public static string? ParseHex(string text)
    {
        var t = text.Trim().ToLowerInvariant();
        if (t.StartsWith('#')) t = t[1..];
        if (Short().IsMatch(t)) return "#" + string.Concat(t.Select(c => $"{c}{c}"));
        return Long().IsMatch(t) ? "#" + t : null;
    }

    public static string RgbToHex(double r, double g, double b) =>
        "#" + string.Concat(new[] { r, g, b }.Select(v => ((int)Geometry.Round(v)).ToString("x2", CultureInfo.InvariantCulture)));

    public static (byte R, byte G, byte B) HexToRgb(string hex)
    {
        byte Part(int i) => byte.Parse(hex.AsSpan(i, 2), NumberStyles.HexNumber, CultureInfo.InvariantCulture);
        return (Part(1), Part(3), Part(5));
    }

    public static Hsv HexToHsv(string hex)
    {
        var rgb = HexToRgb(hex);
        double r = rgb.R / 255.0, g = rgb.G / 255.0, b = rgb.B / 255.0;
        double v = Math.Max(r, Math.Max(g, b)), d = v - Math.Min(r, Math.Min(g, b));
        var h = d == 0 ? 0 : v == r ? ((g - b) / d + 6) % 6 : v == g ? (b - r) / d + 2 : (r - g) / d + 4;
        return new(h * 60, v == 0 ? 0 : d / v, v);
    }

    public static string HsvToHex(Hsv c)
    {
        double Part(int n)
        {
            var k = (n + c.H / 60) % 6;
            return 255 * (c.V - c.V * c.S * Math.Max(0, Math.Min(k, Math.Min(4 - k, 1))));
        }
        return RgbToHex(Part(5), Part(3), Part(1));
    }

    /// <summary>A colour moved part of the way to another, from 0 to 1.</summary>
    public static string Mixed(string hex, string with, double part)
    {
        var (a, b) = (HexToRgb(hex), HexToRgb(with));
        double Step(byte x, byte y) => x + (y - x) * part;
        return RgbToHex(Step(a.R, b.R), Step(a.G, b.G), Step(a.B, b.B));
    }

    /// <summary>Black or white, whichever reads better on the colour.</summary>
    public static string ReadableOn(string hex)
    {
        var (r, g, b) = HexToRgb(hex);
        return (r * 0.299 + g * 0.587 + b * 0.114) / 255 > 0.6 ? "#000000" : "#ffffff";
    }
}
