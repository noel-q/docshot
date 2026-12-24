using DocShot.Core;
using SkiaSharp;
using static DocShot.Core.Geometry;
using static DocShot.Core.Marks;

namespace DocShot;

/// <summary>Draws marks. The capture screen and the finished picture both use this, so they always match.</summary>
public static class Painter
{
    /// <summary>Part of the picture, with its top left corner at <c>X</c>, <c>Y</c> on the desktop.</summary>
    private sealed record Source(SKBitmap Pixels, double X, double Y);

    private static readonly SKSamplingOptions Exact = new(SKFilterMode.Nearest);
    private static readonly SKSamplingOptions Averaged = new(SKFilterMode.Linear, SKMipmapMode.Linear);
    private static readonly SKColor Grey = new(0x80, 0x80, 0x80);

    public static SKColor Tint(string hex, double opacity = 1)
    {
        var (r, g, b) = Colour.HexToRgb(hex);
        return new(r, g, b, (byte)Math.Round(opacity * 255));
    }

    private static SKRect Rect(Box r) => new((float)r.X, (float)r.Y, (float)r.Right, (float)r.Bottom);
    private static SKPoint Point(Pt p) => new((float)p.X, (float)p.Y);

    public static SKBitmap NewBitmap(int width, int height) => new(new SKImageInfo(width, height, SKColorType.Bgra8888, SKAlphaType.Premul));

    /// <summary>Everything a mark can touch: its box, with room for thick lines, arrowheads and shadows.</summary>
    public static Box Reach(Mark m) => Grown(Extent(m), m.Style.Width * 5 + 20);

    public static void DrawMark(SKCanvas g, Mark m, IReadOnlyList<Mark> marks, SKBitmap picture)
    {
        Source? under = null;
        Draw(g, m, marks, () => under = Beneath(m, marks, picture));
        if (under is not null && !ReferenceEquals(under.Pixels, picture)) under.Pixels.Dispose();
    }

    /// <summary><c>under</c> gives what the mark covers. Only blur and pixelate ask for it.</summary>
    private static void Draw(SKCanvas g, Mark m, IReadOnlyList<Mark> marks, Func<Source> under)
    {
        var saved = g.Save();
        if (m.Style.Shadow && m.Kind is not (MarkKind.Blur or MarkKind.Pixelate or MarkKind.Redact or MarkKind.Highlight))
        {
            // Painted once on its own first, so a border doesn't drop a shadow onto its own fill.
            using var shadow = SKImageFilter.CreateDropShadow(2, 3, 4, 4, SKColors.Black.WithAlpha(140));
            using var layer = new SKPaint { ImageFilter = shadow };
            g.SaveLayer(Rect(Reach(m)), layer);
        }
        Paint(g, m, marks, under);
        g.RestoreToCount(saved);
    }

    private static void Paint(SKCanvas g, Mark m, IReadOnlyList<Mark> marks, Func<Source> under)
    {
        var s = m.Style;
        using var line = new SKPaint
        {
            IsAntialias = true, Style = SKPaintStyle.Stroke, Color = Tint(s.Colour), StrokeWidth = (float)s.Width,
            StrokeCap = SKStrokeCap.Round, StrokeJoin = SKStrokeJoin.Round, StrokeMiter = 10,
        };
        using var fill = new SKPaint { IsAntialias = true, Color = Tint(s.Colour) };
        var angle = AngleOf(m);
        var upright = g.TotalMatrix;
        if (angle != 0)
        {
            var c = Centre(Bounds(m));
            g.RotateRadians((float)angle, (float)c.X, (float)c.Y);
        }
        switch (m)
        {
            case BoxMark { Kind: MarkKind.Rectangle or MarkKind.Ellipse } b:
            {
                using var outline = new SKPathBuilder();
                var r = Rect(b.Rect);
                if (b.Kind == MarkKind.Ellipse) outline.AddArc(r, 0, 360);
                else if (s.Corner > 0)
                {
                    var corner = (float)Math.Min(s.Corner, Math.Min(b.Rect.Width / 2, b.Rect.Height / 2));
                    using var round = new SKRoundRect(r, corner);
                    outline.AddRoundRect(round, SKPathDirection.Clockwise, 0);
                }
                else { line.StrokeJoin = SKStrokeJoin.Miter; outline.AddRect(r); }
                using var path = outline.Detach();
                if (s.Shape != ShapeStyle.Outline)
                {
                    fill.Color = Tint(s.Shape == ShapeStyle.Both ? s.Fill : s.Colour, s.FillOpacity);
                    g.DrawPath(path, fill);
                }
                if (s.Shape != ShapeStyle.Filled) { SetDash(line, s); g.DrawPath(path, line); }
                break;
            }
            case BoxMark { Kind: MarkKind.Redact } b:
                fill.Color = SKColors.Black;
                g.DrawRect(Rect(b.Rect), fill);
                break;
            case BoxMark b:
                // Only the shape turns. What shows through it stays lined up with the picture.
                g.ClipRect(Rect(b.Rect), SKClipOperation.Intersect, true);
                g.SetMatrix(upright);
                PaintObscured(g, m.Kind, Extent(m), s.Strength, under());
                break;
            case LineMark { Kind: MarkKind.Line } l:
                SetDash(line, s);
                Segment(g, l.From, l.To, line);
                break;
            case LineMark l: Arrow(g, l, line, fill); break;
            case PathMark p:
            {
                if (p.Kind == MarkKind.Highlight) { line.Color = Tint(s.Colour, 0.4); line.StrokeWidth = (float)HighlightWidth(s.Width); }
                else SetDash(line, s);
                using var stroke = new SKPathBuilder();
                stroke.MoveTo(Point(p.Points[0]));
                foreach (var q in p.Points.AsSpan(1)) stroke.LineTo(Point(q));
                using var path = stroke.Detach();
                g.DrawPath(path, line);
                break;
            }
            case TextMark t:
            {
                var r = Rect(Bounds(t));
                var radius = (float)Math.Min(Math.Min(s.TextSize * 0.2, 12), Math.Min(r.Width, r.Height) / 2);
                if (s.TextFill is not null) { fill.Color = Tint(s.TextFill); g.DrawRoundRect(r, radius, radius, fill); }
                if (s.TextBorder is not null)
                {
                    line.Color = Tint(s.TextBorder);
                    line.StrokeWidth = (float)Math.Max(2, s.TextSize / 14);
                    g.DrawRoundRect(r, radius, radius, line);
                }
                fill.Color = Tint(s.Colour);
                var lines = TextPainter.Lines(t.Text);
                for (var i = 0; i < lines.Length; i++)
                    TextPainter.Draw(g, lines[i], (float)t.At.X, (float)(t.At.Y + s.TextSize * TextPainter.LineHeight * (i + 0.5)), (float)s.TextSize, s.Bold, s.Italic, fill);
                break;
            }
            case StepMark step:
            {
                var r = StepRadius(s.Width);
                var n = StepNumber(marks, m.Id);
                if (n == 0) n = marks.Count(x => x is StepMark) + 1;
                var label = StepLabel(n, s.StepLabels);
                g.DrawCircle(Point(step.At), (float)r, fill);
                fill.Color = Tint(Colour.ReadableOn(s.Colour));
                TextPainter.Draw(g, label, (float)step.At.X, (float)(step.At.Y + r * 0.06), (float)(r * (label.Length > 1 ? 0.95 : 1.15)), true, false, fill, centred: true);
                break;
            }
        }
    }

    private static void Segment(SKCanvas g, Pt a, Pt b, SKPaint line)
    {
        using var builder = new SKPathBuilder();
        builder.MoveTo(Point(a));
        builder.LineTo(Point(b));
        using var path = builder.Detach();
        g.DrawPath(path, line);
    }

    private static void Arrow(SKCanvas g, LineMark m, SKPaint line, SKPaint fill)
    {
        var s = m.Style;
        double angle = AngleTo(m.From, m.To), cos = Math.Cos(angle), sin = Math.Sin(angle), length = Distance(m.From, m.To);
        bool both = s.Heads == Heads.Both, open = s.Heads == Heads.Open;
        var head = Math.Min(Math.Max(s.Width * 4, 14), both ? length / 2 : length);
        // The shaft stops inside a solid head so its round end can't blunt the tip.
        double inset = open ? 0 : head * 0.7, tail = both ? inset : 0;
        using (var shaft = line.Clone())
        {
            SetDash(shaft, s);
            Segment(g, new(m.From.X + tail * cos, m.From.Y + tail * sin), new(m.To.X - inset * cos, m.To.Y - inset * sin), shaft);
        }
        void DrawHead(Pt p, double a)
        {
            Pt Wing(int side) => new(p.X - head * Math.Cos(a + side * Math.PI / 6), p.Y - head * Math.Sin(a + side * Math.PI / 6));
            using var builder = new SKPathBuilder();
            builder.MoveTo(Point(Wing(1)));
            builder.LineTo(Point(p));
            builder.LineTo(Point(Wing(-1)));
            if (!open) builder.Close();
            using var path = builder.Detach();
            g.DrawPath(path, open ? line : fill);
        }
        DrawHead(m.To, angle);
        if (both) DrawHead(m.From, angle + Math.PI);
    }

    private static void SetDash(SKPaint line, Style s)
    {
        var w = (float)s.Width;
        // Dots are zero-length dashes with round ends. Dashes get flat ends, or the ends would close the gaps.
        if (s.Dash != Dash.Solid) line.StrokeCap = s.Dash == Dash.Dot ? SKStrokeCap.Round : SKStrokeCap.Butt;
        line.PathEffect = s.Dash switch
        {
            Dash.Dot => SKPathEffect.CreateDash([0, w * 2], 0),
            Dash.Dash => SKPathEffect.CreateDash([w * 3, w * 2], 0),
            Dash.DashDot => SKPathEffect.CreateDash([w * 3, w * 1.5f, w, w * 1.5f], 0),
            _ => null,
        };
    }

    private static double BlurRadius(double strength) => strength * 2;
    private static double BlockSize(double strength) => 2 + strength * 2;

    /// <summary>The area whose pixels a blur or pixelate mixes together, which is a little more than its box.</summary>
    public static Box Sampled(Mark m) =>
        Grown(Extent(m), m.Kind == MarkKind.Blur ? BlurRadius(m.Style.Strength) * 3 : BlockSize(m.Style.Strength));

    /// <summary>
    /// What a blur or pixelate covers: the picture with every earlier mark already on it.
    /// Working from the bare picture would bring back whatever a redaction underneath had hidden.
    /// </summary>
    private static Source Beneath(Mark m, IReadOnlyList<Mark> marks, SKBitmap picture)
    {
        // A mark still being drawn isn't in the list yet, and goes on top of everything that is.
        Mark[] earlier = [.. marks.TakeWhile(x => x.Id != m.Id)];
        if (earlier.Length == 0) return new(picture, 0, 0);
        var area = Sampled(m);
        // An earlier blur that shows here needs its own surroundings too, or it would come out different.
        foreach (var e in earlier.Reverse())
            if (Obscures(e) && Sampled(e) is var r && Overlaps(r, area)) area = Union(area, r);
        double x = Math.Max(0, Math.Floor(area.X)), y = Math.Max(0, Math.Floor(area.Y));
        var width = (int)Math.Max(1, Math.Min(picture.Width, Math.Ceiling(area.Right)) - x);
        var height = (int)Math.Max(1, Math.Min(picture.Height, Math.Ceiling(area.Bottom)) - y);
        var pixels = NewBitmap(width, height);
        var source = new Source(pixels, x, y);
        using var g = new SKCanvas(pixels);
        g.Translate((float)-x, (float)-y);
        g.DrawBitmap(picture, 0, 0, Exact);
        // Drawn in order, so what is on the canvas so far is what each one covers. A copy, as nothing can be drawn onto itself.
        foreach (var e in earlier)
        {
            SKBitmap? copy = null;
            Draw(g, e, marks, () => new(copy = pixels.Copy(), x, y));
            copy?.Dispose();
        }
        return source;
    }

    /// <summary>Fills <c>r</c> with the hidden version of <c>under</c>. The caller has already clipped to the shape.</summary>
    private static void PaintObscured(SKCanvas g, MarkKind kind, Box r, double strength, Source under)
    {
        if (r.Width < 1 || r.Height < 1) return;
        if (kind == MarkKind.Blur)
        {
            // Drawn from a little outside the box, or its edges would fade into the sharp picture.
            double radius = BlurRadius(strength), pad = radius * 3;
            double x = Math.Max(under.X, r.X - pad), y = Math.Max(under.Y, r.Y - pad);
            double right = Math.Min(under.X + under.Pixels.Width, r.Right + pad), bottom = Math.Min(under.Y + under.Pixels.Height, r.Bottom + pad);
            if (right <= x || bottom <= y) return;
            // The plain colour underneath stops sharp pixels showing through at the desktop's edge.
            using var plain = new SKPaint { Color = Grey };
            g.DrawRect(Rect(r), plain);
            using var blur = SKImageFilter.CreateBlur((float)radius, (float)radius);
            using var paint = new SKPaint { ImageFilter = blur };
            var area = new Box(x, y, right - x, bottom - y);
            g.DrawBitmap(under.Pixels, Rect(area with { X = x - under.X, Y = y - under.Y }), Rect(area), new SKSamplingOptions(SKFilterMode.Linear), paint);
            return;
        }
        var block = BlockSize(strength);
        int cols = Math.Max(1, (int)Math.Ceiling(r.Width / block)), rows = Math.Max(1, (int)Math.Ceiling(r.Height / block));
        using var small = NewBitmap(cols, rows);
        using (var c = new SKCanvas(small))
        {
            // Solid first. Blocks past the desktop's edge would otherwise be part see-through, with the sharp picture behind them.
            c.Clear(Grey);
            using var smooth = new SKPaint { IsAntialias = true };
            var all = new Box(r.X, r.Y, cols * block, rows * block);
            double x = Math.Max(under.X, all.X), y = Math.Max(under.Y, all.Y);
            double right = Math.Min(under.X + under.Pixels.Width, all.Right), bottom = Math.Min(under.Y + under.Pixels.Height, all.Bottom);
            if (right > x && bottom > y)
                c.DrawBitmap(under.Pixels, Rect(new(x - under.X, y - under.Y, right - x, bottom - y)),
                    Rect(new((x - r.X) / block, (y - r.Y) / block, (right - x) / block, (bottom - y) / block)), Averaged, smooth);
        }
        g.DrawBitmap(small, Rect(new(r.X, r.Y, cols * block, rows * block)), Exact);
    }

    /// <summary>The finished picture: the region with its marks, at the desktop's own pixels.</summary>
    public static SKBitmap Flatten(SKBitmap picture, IReadOnlyList<Mark> marks, Box region)
    {
        var result = NewBitmap((int)region.Width, (int)region.Height);
        using var g = new SKCanvas(result);
        g.Translate((float)-region.X, (float)-region.Y);
        g.DrawBitmap(picture, 0, 0, Exact);
        foreach (var m in marks) DrawMark(g, m, marks, picture);
        return result;
    }
}
