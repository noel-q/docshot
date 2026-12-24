namespace DocShot.Core;

/// <summary>All geometry is in physical pixels of the frozen desktop picture, origin top left.</summary>
public readonly record struct Pt(double X, double Y);
public readonly record struct Box(double X, double Y, double Width, double Height)
{
    public double Right => X + Width;
    public double Bottom => Y + Height;
}
public readonly record struct Extent(double Width, double Height);

/// <summary>Grab points on regions and marks. Lines have ends, and boxes and text have one that turns them.</summary>
public enum Handle { None, NW, NE, SE, SW, N, E, S, W, From, To, Turn, Move }

public static class Geometry
{
    /// <summary>Halves go up, also below zero.</summary>
    public static double Round(double v) => Math.Floor(v + 0.5);

    public static bool Contains(Box r, Pt p) => p.X >= r.X && p.Y >= r.Y && p.X < r.X + r.Width && p.Y < r.Y + r.Height;
    public static Pt Centre(Box r) => new(r.X + r.Width / 2, r.Y + r.Height / 2);
    public static double Distance(Pt a, Pt b) => Math.Sqrt((a.X - b.X) * (a.X - b.X) + (a.Y - b.Y) * (a.Y - b.Y));
    public static Box Grown(Box r, double by) => new(r.X - by, r.Y - by, r.Width + by * 2, r.Height + by * 2);
    public static bool Overlaps(Box a, Box b) => a.X < b.Right && a.Y < b.Bottom && a.Right > b.X && a.Bottom > b.Y;

    public static Box Union(Box a, Box b)
    {
        double x = Math.Min(a.X, b.X), y = Math.Min(a.Y, b.Y);
        return new(x, y, Math.Max(a.Right, b.Right) - x, Math.Max(a.Bottom, b.Bottom) - y);
    }

    public static Box RectFrom(Pt a, Pt b)
    {
        double x = Math.Min(a.X, b.X), y = Math.Min(a.Y, b.Y);
        return new(x, y, Math.Max(a.X, b.X) - x, Math.Max(a.Y, b.Y) - y);
    }

    /// <summary>The far corner that makes the shape from <c>a</c> to <c>b</c> a square, growing towards <c>b</c>.</summary>
    public static Pt SquareCorner(Pt a, Pt b)
    {
        var side = Math.Max(Math.Abs(b.X - a.X), Math.Abs(b.Y - a.Y));
        return new(a.X + (b.X < a.X ? -side : side), a.Y + (b.Y < a.Y ? -side : side));
    }

    /// <summary><c>b</c> turned round <c>a</c> to the nearest 45 degrees.</summary>
    public static Pt SnapAngle(Pt a, Pt b)
    {
        const double step = Math.PI / 4;
        double angle = Round(Math.Atan2(b.Y - a.Y, b.X - a.X) / step) * step, length = Distance(a, b);
        return new(a.X + length * Math.Cos(angle), a.Y + length * Math.Sin(angle));
    }

    /// <summary>Whole pixels, cut to <c>bounds</c>. Null when nothing is left.</summary>
    public static Box? Clip(Box r, Box bounds)
    {
        double x = Math.Max(Round(r.X), bounds.X), y = Math.Max(Round(r.Y), bounds.Y);
        double right = Math.Min(Round(r.Right), bounds.Right), bottom = Math.Min(Round(r.Bottom), bounds.Bottom);
        return right > x && bottom > y ? new Box(x, y, right - x, bottom - y) : null;
    }

    /// <summary>Moves a rect without changing its size, stopping at the edges of <c>bounds</c>.</summary>
    public static Box MoveWithin(Box r, double dx, double dy, Box bounds) => r with
    {
        X = Math.Max(bounds.X, Math.Min(r.X + dx, bounds.Right - r.Width)),
        Y = Math.Max(bounds.Y, Math.Min(r.Y + dy, bounds.Bottom - r.Height)),
    };

    public static (Handle Handle, Pt At)[] HandlePoints(Box r)
    {
        var mid = Centre(r);
        return
        [
            (Handle.NW, new(r.X, r.Y)), (Handle.NE, new(r.Right, r.Y)), (Handle.SE, new(r.Right, r.Bottom)), (Handle.SW, new(r.X, r.Bottom)),
            (Handle.N, new(mid.X, r.Y)), (Handle.E, new(r.Right, mid.Y)), (Handle.S, new(mid.X, r.Bottom)), (Handle.W, new(r.X, mid.Y)),
        ];
    }

    /// <summary>The rect with one handle dragged to <c>p</c>. Dragging past the far side flips it.</summary>
    public static Box ResizeRect(Box r, Handle handle, Pt p)
    {
        double left = r.X, top = r.Y, right = r.Right, bottom = r.Bottom;
        if (handle is Handle.NW or Handle.W or Handle.SW) left = p.X;
        if (handle is Handle.NE or Handle.E or Handle.SE) right = p.X;
        if (handle is Handle.NW or Handle.N or Handle.NE) top = p.Y;
        if (handle is Handle.SW or Handle.S or Handle.SE) bottom = p.Y;
        return RectFrom(new(left, top), new(right, bottom));
    }

    public static double DistanceToSegment(Pt p, Pt a, Pt b)
    {
        double dx = b.X - a.X, dy = b.Y - a.Y, length = dx * dx + dy * dy;
        var t = length == 0 ? 0 : Math.Clamp(((p.X - a.X) * dx + (p.Y - a.Y) * dy) / length, 0, 1);
        return Distance(p, new(a.X + t * dx, a.Y + t * dy));
    }

    /// <summary><c>p</c> turned round <c>about</c> by an angle in radians, clockwise on screen.</summary>
    public static Pt Turned(Pt p, Pt about, double angle)
    {
        if (angle == 0) return p;
        double cos = Math.Cos(angle), sin = Math.Sin(angle), x = p.X - about.X, y = p.Y - about.Y;
        return new(about.X + x * cos - y * sin, about.Y + x * sin + y * cos);
    }

    public static double AngleTo(Pt from, Pt to) => Math.Atan2(to.Y - from.Y, to.X - from.X);
}
