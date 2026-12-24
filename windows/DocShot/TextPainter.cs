using System.Buffers.Binary;
using System.Globalization;
using DocShot.Core;
using SkiaSharp;
using SkiaSharp.HarfBuzz;

namespace DocShot;

/// <summary>Measures and draws text. Letters the main font doesn't have, such as emoji, come from one that does.</summary>
public static class TextPainter
{
    public const double LineHeight = 1.25;
    public const string FontFamily = "Segoe UI";
    private const string EmojiFamily = "Segoe UI Emoji";

    private sealed record Face(SKTypeface Typeface, SKFont Probe, SKShaper Shaper, float Middle);
    private static readonly Dictionary<(string, bool, bool), Face> Faces = [];
    private static readonly Dictionary<nint, Face> Fallbacks = [];

    private static Face Load(SKTypeface typeface) => new(typeface, new SKFont(typeface), new SKShaper(typeface), MiddleOf(typeface));

    private static Face MainFace(bool bold, bool italic)
    {
        if (Faces.TryGetValue((FontFamily, bold, italic), out var face)) return face;
        var typeface = SKTypeface.FromFamilyName(FontFamily, bold ? SKFontStyleWeight.Bold : SKFontStyleWeight.Normal, SKFontStyleWidth.Normal,
            italic ? SKFontStyleSlant.Italic : SKFontStyleSlant.Upright) ?? SKTypeface.Default;
        return Faces[(FontFamily, bold, italic)] = Load(typeface);
    }

    /// <summary>How far the baseline is below the middle of the letters, for a size of 1. It is the font's own ascent and descent, made to add up to 1.</summary>
    private static float MiddleOf(SKTypeface typeface)
    {
        var os2 = typeface.GetTableData(0x4F532F32);
        if (os2 is null || os2.Length < 72) return 0.35f;
        float up = BinaryPrimitives.ReadInt16BigEndian(os2.AsSpan(68)), down = -BinaryPrimitives.ReadInt16BigEndian(os2.AsSpan(70));
        return up + down <= 0 ? 0.35f : (up - down) / (up + down) / 2;
    }

    /// <summary>The line cut wherever the font has to change.</summary>
    private static List<(string Text, Face Face)> Runs(string line, Face main)
    {
        var runs = new List<(string, Face)>();
        var parts = StringInfo.GetTextElementEnumerator(line);
        while (parts.MoveNext())
        {
            var part = parts.GetTextElement();
            var face = main;
            var letter = char.ConvertToUtf32(char.IsSurrogate(part[0]) && part.Length < 2 ? "\uFFFD" : part, 0);
            // An emoji asked for in colour uses the emoji font, even where the main one has a plain version.
            var emoji = part.Contains('\uFE0F');
            if ((emoji || main.Probe.GetGlyph(letter) == 0) &&
                SKFontManager.Default.MatchCharacter(emoji ? EmojiFamily : null, main.Typeface.FontStyle, null, letter) is { } other)
            {
                if (!Fallbacks.TryGetValue(other.Handle, out face)) Fallbacks[other.Handle] = face = Load(other);
            }
            if (runs.Count > 0 && ReferenceEquals(runs[^1].Item2, face)) runs[^1] = (runs[^1].Item1 + part, face);
            else runs.Add((part, face));
        }
        return runs;
    }

    /// <summary>Level text sits on whole pixels, which keeps it crisp. Turned text can't.</summary>
    private static SKFont Font(Face face, float size, bool level = true, bool bold = false) => new(face.Typeface, size)
    {
        // A borrowed font without a bold version is thickened. Emoji are pictures, so they stay as they are.
        Embolden = bold && face.Typeface.FontStyle.Weight < 600 && face.Typeface.FamilyName != EmojiFamily,
        Subpixel = true, Edging = SKFontEdging.Antialias, Hinting = level ? SKFontHinting.Slight : SKFontHinting.None, LinearMetrics = true,
    };

    private static float Width(string line, Face main, float size)
    {
        float width = 0;
        foreach (var (text, face) in Runs(line, main))
        {
            using var font = Font(face, size);
            width += face.Shaper.Shape(text, font).Width;
        }
        return width;
    }

    public static string[] Lines(string text) => text.Replace("\r\n", "\n").Replace('\t', ' ').Split('\n');

    public static Extent Measure(string text, Style style)
    {
        var lines = Lines(text);
        var main = MainFace(style.Bold, style.Italic);
        return new(Math.Ceiling(lines.Max(l => Width(l, main, (float)style.TextSize))), Math.Ceiling(lines.Length * style.TextSize * LineHeight));
    }

    /// <summary>Draws one line with the middle of its letters at <c>y</c>.</summary>
    public static void Draw(SKCanvas g, string line, float x, float y, float size, bool bold, bool italic, SKPaint paint, bool centred = false)
    {
        var main = MainFace(bold, italic);
        if (centred) x -= Width(line, main, size) / 2;
        var level = g.TotalMatrix is { SkewX: 0, SkewY: 0 };
        foreach (var (text, face) in Runs(line, main))
        {
            using var font = Font(face, size, level, bold);
            g.DrawShapedText(face.Shaper, text, x, y + main.Middle * size, SKTextAlign.Left, font, paint);
            x += face.Shaper.Shape(text, font).Width;
        }
    }
}
