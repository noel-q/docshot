using static DocShot.Core.Geometry;

namespace DocShot.Core;

public enum MarkKind { Rectangle, Ellipse, Redact, Blur, Pixelate, Arrow, Line, Pen, Highlight, Text, Step }

/// <summary>Something drawn on the picture. Marks never change; an edit makes a new one with the same id.</summary>
public abstract record Mark(int Id, MarkKind Kind, Style Style);
public sealed record BoxMark(int Id, MarkKind Kind, Style Style, Box Rect, double Angle) : Mark(Id, Kind, Style);
public sealed record LineMark(int Id, MarkKind Kind, Style Style, Pt From, Pt To) : Mark(Id, Kind, Style);
public sealed record PathMark(int Id, MarkKind Kind, Style Style, Pt[] Points) : Mark(Id, Kind, Style);
public sealed record TextMark(int Id, Style Style, Pt At, string Text, Extent Size, double Angle) : Mark(Id, MarkKind.Text, Style);
public sealed record StepMark(int Id, Style Style, Pt At) : Mark(Id, MarkKind.Step, Style);

public static class Marks
{
    public static double HighlightWidth(double width) => width * 2.5 + 8;
    public static double StepRadius(double width) => 12 + width * 2;
    /// <summary>Space round text that has a fill or a border.</summary>
    public static double TextPadding(Style s) => s.TextFill is not null || s.TextBorder is not null ? Round(s.TextSize * 0.35) : 0;
    public static bool Obscures(Mark m) => m.Kind is MarkKind.Blur or MarkKind.Pixelate;
    public static bool CanTurn(Mark m) => m is BoxMark or TextMark;

    /// <summary>Where the mark is before it is turned.</summary>
    public static Box Bounds(Mark m)
    {
        switch (m)
        {
            case LineMark l: return RectFrom(l.From, l.To);
            case PathMark p:
                double left = double.MaxValue, top = left, right = double.MinValue, bottom = right;
                foreach (var q in p.Points)
                {
                    left = Math.Min(left, q.X); right = Math.Max(right, q.X);
                    top = Math.Min(top, q.Y); bottom = Math.Max(bottom, q.Y);
                }
                return new(left, top, right - left, bottom - top);
            case TextMark t:
                var pad = TextPadding(t.Style);
                return new(t.At.X - pad, t.At.Y - pad, t.Size.Width + pad * 2, t.Size.Height + pad * 2);
            case StepMark s:
                var r = StepRadius(s.Style.Width);
                return new(s.At.X - r, s.At.Y - r, r * 2, r * 2);
            default: return ((BoxMark)m).Rect;
        }
    }

    public static double AngleOf(Mark m) => m switch { BoxMark b => b.Angle, TextMark t => t.Angle, _ => 0 };

    /// <summary>The mark's corners as they are on screen, clockwise from its own top left.</summary>
    public static Pt[] Corners(Mark m)
    {
        var r = Bounds(m);
        Pt c = Centre(r);
        var angle = AngleOf(m);
        return [Turned(new(r.X, r.Y), c, angle), Turned(new(r.Right, r.Y), c, angle), Turned(new(r.Right, r.Bottom), c, angle), Turned(new(r.X, r.Bottom), c, angle)];
    }

    /// <summary>The upright box round the mark once turned.</summary>
    public static Box Extent(Mark m)
    {
        var c = Corners(m);
        return RectFrom(new(c.Min(p => p.X), c.Min(p => p.Y)), new(c.Max(p => p.X), c.Max(p => p.Y)));
    }

    /// <summary>Whether a press at <c>p</c> picks this mark up. Outlined shapes count inside as well as on the line.</summary>
    public static bool Hits(Mark m, Pt p, double tolerance)
    {
        switch (m)
        {
            case LineMark l: return DistanceToSegment(p, l.From, l.To) <= tolerance + l.Style.Width / 2;
            case PathMark path:
                var reach = tolerance + (path.Kind == MarkKind.Pen ? path.Style.Width : HighlightWidth(path.Style.Width)) / 2;
                for (var i = 0; i < path.Points.Length; i++)
                    if (DistanceToSegment(p, path.Points[Math.Max(0, i - 1)], path.Points[i]) <= reach) return true;
                return false;
            case StepMark s: return Distance(p, s.At) <= StepRadius(s.Style.Width) + tolerance;
            default:
                var r = Bounds(m);
                return Contains(Grown(r, tolerance), Turned(p, Centre(r), -AngleOf(m)));
        }
    }

    /// <summary>
    /// Whether a press moves the mark just drawn while its tool is still active, instead of drawing the next one. An outline
    /// is held by its edge, so there is room to draw inside it. Pen strokes never are: handwriting puts them close together.
    /// </summary>
    public static bool Grips(Mark m, Pt p, double tolerance)
    {
        if (m is PathMark || !Hits(m, p, tolerance)) return false;
        if (m is not BoxMark { Kind: MarkKind.Rectangle or MarkKind.Ellipse, Style.Shape: ShapeStyle.Outline } box) return true;
        var r = box.Rect;
        Pt c = Centre(r), q = Turned(p, c, -box.Angle);
        var reach = tolerance + m.Style.Width / 2;
        if (m.Kind == MarkKind.Rectangle) return !Contains(Grown(r, -reach), q) || Math.Min(r.Width, r.Height) <= reach * 2;
        double x = r.Width / 2 - reach, y = r.Height / 2 - reach;
        return x <= 0 || y <= 0 || Math.Pow((q.X - c.X) / x, 2) + Math.Pow((q.Y - c.Y) / y, 2) >= 1;
    }

    public static Mark? MarkAt(IReadOnlyList<Mark> marks, Pt p, double tolerance) => marks.LastOrDefault(m => Hits(m, p, tolerance));

    public static Mark Moved(Mark m, double dx, double dy)
    {
        Pt Shift(Pt p) => new(p.X + dx, p.Y + dy);
        return m switch
        {
            LineMark l => l with { From = Shift(l.From), To = Shift(l.To) },
            PathMark p => p with { Points = Array.ConvertAll(p.Points, Shift) },
            TextMark t => t with { At = Shift(t.At) },
            StepMark s => s with { At = Shift(s.At) },
            BoxMark b => b with { Rect = b.Rect with { X = b.Rect.X + dx, Y = b.Rect.Y + dy } },
            _ => m,
        };
    }

    private const double TurnGap = 28;

    /// <summary>The handle that turns a mark: above it, or below when that would be off the top of the desktop.</summary>
    private static Pt TurnHandle(Mark m)
    {
        var r = Bounds(m);
        Pt c = Centre(r), above = Turned(new(c.X, r.Y - TurnGap), c, AngleOf(m));
        return above.Y >= 8 ? above : Turned(new(c.X, r.Bottom + TurnGap), c, AngleOf(m));
    }

    /// <summary>Lines are repointed by their ends, boxes by their corners. Boxes and text can be turned.</summary>
    public static (Handle Handle, Pt At)[] MarkHandles(Mark m)
    {
        switch (m)
        {
            case LineMark l: return [(Handle.From, l.From), (Handle.To, l.To)];
            case PathMark or StepMark: return [];
            case TextMark: return [(Handle.Turn, TurnHandle(m))];
            default:
                var c = Corners(m);
                return [(Handle.NW, c[0]), (Handle.NE, c[1]), (Handle.SE, c[2]), (Handle.SW, c[3]), (Handle.Turn, TurnHandle(m))];
        }
    }

    public static Mark Resized(Mark m, Handle handle, Pt p)
    {
        if (m is LineMark l) return handle == Handle.From ? l with { From = p } : l with { To = p };
        var opposite = handle switch { Handle.NW => 2, Handle.NE => 3, Handle.SE => 0, Handle.SW => 1, _ => -1 };
        if (m is not BoxMark b || opposite < 0) return m;
        // The opposite corner stays where it is on screen, whatever the angle.
        var @fixed = Corners(m)[opposite];
        var middle = new Pt((@fixed.X + p.X) / 2, (@fixed.Y + p.Y) / 2);
        return b with { Rect = RectFrom(Turned(@fixed, middle, -b.Angle), Turned(p, middle, -b.Angle)) };
    }

    /// <summary>The mark turned to an angle, settling on level when it is close, or on 15 degree steps with <c>steps</c>.</summary>
    public static Mark TurnedTo(Mark m, double angle, bool steps)
    {
        const double quarterTurn = Math.PI / 2, near = Math.PI / 60, full = Math.PI * 2, step = Math.PI / 12;
        var quarter = Round(angle / quarterTurn) * quarterTurn;
        var settled = steps ? Round(angle / step) * step : Math.Abs(angle - quarter) < near ? quarter : angle;
        var a = (settled % full + full) % full;
        return m switch { BoxMark b => b with { Angle = a }, TextMark t => t with { Angle = a }, _ => m };
    }

    /// <summary>The text with new words or style. Its top left corner stays put on screen, even when it is turned.</summary>
    public static TextMark Reworded(TextMark m, string text, Style style, Extent size)
    {
        var corner = Turned(m.At, new(m.At.X + m.Size.Width / 2, m.At.Y + m.Size.Height / 2), m.Angle);
        var half = Turned(new(size.Width / 2, size.Height / 2), new(0, 0), m.Angle);
        return m with { Text = text, Style = style, Size = size, At = new(corner.X + half.X - size.Width / 2, corner.Y + half.Y - size.Height / 2) };
    }

    /// <summary>Steps are numbered by the order they were placed, so deleting one closes the gap.</summary>
    public static int StepNumber(IReadOnlyList<Mark> marks, int id)
    {
        var n = 0;
        foreach (var m in marks)
        {
            if (m is not StepMark) continue;
            n++;
            if (m.Id == id) return n;
        }
        return 0;
    }

    /// <summary>A, B … Z, AA, AB and so on, or the number itself.</summary>
    public static string StepLabel(int n, StepLabels labels)
    {
        if (labels == StepLabels.Numbers) return n.ToString(System.Globalization.CultureInfo.InvariantCulture);
        var text = "";
        for (var left = n; left > 0; left = (left - 1) / 26) text = (char)('A' + (left - 1) % 26) + text;
        return text;
    }
}
