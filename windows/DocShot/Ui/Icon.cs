using System.Globalization;
using System.Windows;
using System.Windows.Documents;
using System.Windows.Media;
using System.Xml.Linq;
using SkiaSharp;

namespace DocShot.Ui;

/// <summary>Line icons on a 20 by 20 grid, written as SVG and drawn in the colour of the text round them.</summary>
internal sealed class Icon : FrameworkElement
{
    public const string
        Copy = """<rect x="7" y="7" width="10" height="10" rx="2"/><path d="M13 7V5a2 2 0 00-2-2H5a2 2 0 00-2 2v6a2 2 0 002 2h2"/>""",
        Save = """<path d="M10 3v9M6 9l4 4 4-4M3 16h14"/>""",
        Edit = """<path d="M4 16l1-4 8.5-8.5 3 3L8 15z"/>""",
        Pin = """<path d="M7 3h6l-1 5 3 3H5l3-3zM10 11v6"/>""",
        Again = """<path d="M3 7V3h4M13 3h4v4M17 13v4h-4M7 17H3v-4"/><path d="M7.5 10h5M10 7.5v5"/>""",
        Close = """<path d="M5 5l10 10M15 5L5 15"/>""",
        Undo = """<path d="M7 4L3 8l4 4M3 8h9a5 5 0 010 10H9"/>""",
        Redo = """<path d="M13 4l4 4-4 4M17 8H8a5 5 0 000 10h3"/>""",
        Back = """<path d="M4 10a6 6 0 116 6M4 10l-2-2.5M4 10l2.5-2M10 7v3.5l2 1.5"/>""",
        Settings = """<path d="M3 6h8M15 6h2M3 14h2M9 14h8"/><circle cx="13" cy="6" r="2"/><circle cx="7" cy="14" r="2"/>""",
        Chevron = """<path d="M5 8l5 5 5-5"/>""",
        Dropper = """<path d="M11 6l3 3M12.5 4.5a2 2 0 013 3L13 10l-3-3zM10.5 7.5L4 14v2h2l6.5-6.5"/>""";

    public static readonly DependencyProperty ForegroundProperty = TextElement.ForegroundProperty.AddOwner(typeof(Icon),
        new FrameworkPropertyMetadata(Brushes.Black, FrameworkPropertyMetadataOptions.Inherits | FrameworkPropertyMetadataOptions.AffectsRender));

    private sealed record Shape(Geometry Outline, bool Filled, double? Width, bool Flat, double[]? Dash);
    private static readonly Dictionary<string, Shape[]> Known = [];

    private readonly Shape[] shapes;
    private readonly double thickness;

    public Icon(string svg, double size = 18, double thickness = 1.6)
    {
        if (!Known.TryGetValue(svg, out var found)) Known[svg] = found = [.. XElement.Parse($"<svg>{svg}</svg>").Elements().Select(Read)];
        shapes = found;
        this.thickness = thickness;
        (Width, Height, IsHitTestVisible) = (size, size, false);
    }

    private static double Number(XElement e, string name) => double.Parse(e.Attribute(name)?.Value ?? "0", CultureInfo.InvariantCulture);

    private static Shape Read(XElement e)
    {
        Geometry outline = e.Name.LocalName switch
        {
            "rect" => new RectangleGeometry(new(Number(e, "x"), Number(e, "y"), Number(e, "width"), Number(e, "height")), Number(e, "rx"), Number(e, "rx")),
            "circle" => new EllipseGeometry(new(Number(e, "cx"), Number(e, "cy")), Number(e, "r"), Number(e, "r")),
            "ellipse" => new EllipseGeometry(new(Number(e, "cx"), Number(e, "cy")), Number(e, "rx"), Number(e, "ry")),
            _ => Path(e.Attribute("d")!.Value),
        };
        outline.Freeze();
        var dash = e.Attribute("stroke-dasharray")?.Value.Split(' ').Select(v => double.Parse(v, CultureInfo.InvariantCulture)).ToArray();
        return new(outline, e.Attribute("fill") is not null, e.Attribute("stroke-width") is null ? null : Number(e, "stroke-width"), e.Attribute("stroke-linecap") is not null, dash);
    }

    /// <summary>WPF can't read every short form SVG allows, so Skia writes the path out in full first.</summary>
    private static Geometry Path(string d)
    {
        using var path = SKPath.ParseSvgPathData(d);
        return Geometry.Parse(path.ToSvgPathData());
    }

    protected override void OnRender(DrawingContext g)
    {
        var colour = (Brush)GetValue(ForegroundProperty);
        g.PushTransform(new ScaleTransform(Width / 20, Height / 20));
        foreach (var s in shapes)
        {
            var width = s.Width ?? thickness;
            var cap = s.Flat ? PenLineCap.Flat : PenLineCap.Round;
            var pen = new Pen(colour, width) { StartLineCap = cap, EndLineCap = cap, DashCap = cap, LineJoin = PenLineJoin.Round };
            if (s.Dash is { } dash) pen.DashStyle = new(dash.Select(v => v / width), 0);
            g.DrawGeometry(s.Filled ? colour : null, pen, s.Outline);
        }
        g.Pop();
    }
}
