using DocShot.Core;
using SkiaSharp;
using Xunit;

namespace DocShot.Tests;

/// <summary>Nothing may bring back what a redaction hides. The picture is white with a red secret in the middle.</summary>
public class PainterTests
{
    private static readonly Box Whole = new(0, 0, 300, 200);
    private static int nextId;

    private static SKBitmap Picture(Action<SKCanvas> draw)
    {
        var picture = Painter.NewBitmap(300, 200);
        using var g = new SKCanvas(picture);
        g.Clear(SKColors.White);
        draw(g);
        picture.SetImmutable();
        return picture;
    }

    private static SKBitmap Secret() => Picture(g => { using var red = new SKPaint { Color = SKColors.Red }; g.DrawRect(90, 70, 100, 50, red); });
    private static BoxMark Mark(MarkKind kind, double x, double y, double w, double h, double strength = 6, double angle = 0) =>
        new(++nextId, kind, Style.Default with { Strength = strength }, new(x, y, w, h), angle);
    private static Mark Hide() => Mark(MarkKind.Redact, 80, 60, 120, 70);

    /// <summary>The most red of any pixel. White, black and grey have none.</summary>
    private static int Red(SKBitmap b)
    {
        var p = b.GetPixelSpan();
        var most = 0;
        for (var i = 0; i < p.Length; i += 4) most = Math.Max(most, p[i + 2] - p[i + 1]);
        return most;
    }

    [Theory]
    [InlineData(MarkKind.Blur, 2)] [InlineData(MarkKind.Blur, 6)] [InlineData(MarkKind.Blur, 20)]
    [InlineData(MarkKind.Pixelate, 2)] [InlineData(MarkKind.Pixelate, 6)] [InlineData(MarkKind.Pixelate, 20)]
    public void Blur_and_pixelate_never_bring_back_a_redaction(MarkKind kind, double strength)
    {
        using var picture = Secret();
        Assert.Equal(255, Red(picture));
        Mark[][] cases =
        [
            [Hide(), Mark(kind, 60, 40, 160, 110, strength)],
            [Hide(), Mark(kind, 60, 40, 160, 110, strength, 0.5)],
            [Hide(), Mark(kind, 130.4, 50.7, 120, 60, strength)],
            [Hide(), Mark(MarkKind.Blur, 60, 40, 100, 110, strength), Mark(MarkKind.Pixelate, 120, 40, 100, 110, strength, 0.2), Mark(kind, 50, 30, 200, 130, strength)],
        ];
        foreach (var marks in cases)
        {
            using var result = Painter.Flatten(picture, marks, Whole);
            Assert.Equal(0, Red(result));
        }
        // One still being drawn isn't in the list yet.
        Mark[] hidden = [Hide()];
        using var live = Painter.Flatten(picture, hidden, Whole);
        using (var g = new SKCanvas(live)) Painter.DrawMark(g, Mark(kind, 60, 40, 160, 110, strength), hidden, picture);
        Assert.Equal(0, Red(live));
    }

    [Theory]
    [InlineData(MarkKind.Blur)] [InlineData(MarkKind.Pixelate)]
    public void Fine_detail_never_shows_at_the_edge_of_the_desktop(MarkKind kind)
    {
        using var stripes = Picture(g =>
        {
            using var red = new SKPaint { Color = SKColors.Red };
            for (var x = 0; x < 300; x += 2) g.DrawRect(x, 0, 1, 200, red);
        });
        foreach (var strength in new[] { 2.0, 6, 20 })
        {
            using var result = Painter.Flatten(stripes, [Mark(kind, 251, 151, 80, 80, strength)], Whole);
            for (var y = 153; y < 200; y++)
                for (var x = 253; x < 299; x++)
                {
                    // A stripe differs from both its neighbours. The edge of a block differs from only one.
                    int Green(int at) => result.GetPixel(at, y).Green;
                    Assert.True(Math.Min(Math.Abs(Green(x) - Green(x - 1)), Math.Abs(Green(x) - Green(x + 1))) < 12, $"strength {strength} at {x}, {y}");
                }
        }
    }

    [Fact] public void The_finished_picture_is_exact_where_nothing_was_drawn()
    {
        using var picture = Secret();
        using var result = Painter.Flatten(picture, [Mark(MarkKind.Redact, 0, 0, 20, 20)], new(85, 65, 50, 40));
        for (var y = 0; y < 40; y++) for (var x = 0; x < 50; x++) Assert.Equal(picture.GetPixel(x + 85, y + 65), result.GetPixel(x, y));
    }
}
