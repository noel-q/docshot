using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using DocShot.Core;
using SkiaSharp;

namespace DocShot.Ui;

/// <summary>
/// A see-through picture over the desktop that marks are drawn on. It takes no memory until there is something to draw, and
/// only the part that changed is drawn again.
/// </summary>
internal sealed class MarkLayer : Image
{
    private WriteableBitmap? pixels;
    private int width, height;

    public MarkLayer() { IsHitTestVisible = false; Stretch = Stretch.Fill; RenderOptions.SetBitmapScalingMode(this, BitmapScalingMode.NearestNeighbor); }

    public void Fit(int w, int h, double scale)
    {
        if (w != width || h != height) { Clear(); (width, height) = (w, h); }
        (Width, Height) = (w / scale, h / scale);
    }

    public void Clear() { pixels = null; Source = null; }

    public void Redraw(Box area, Action<SKCanvas> draw)
    {
        int x = (int)Math.Clamp(Math.Floor(area.X), 0, width), y = (int)Math.Clamp(Math.Floor(area.Y), 0, height);
        int right = (int)Math.Clamp(Math.Ceiling(area.Right), 0, width), bottom = (int)Math.Clamp(Math.Ceiling(area.Bottom), 0, height);
        if (right <= x || bottom <= y) return;
        if (pixels is null) Source = pixels = new WriteableBitmap(width, height, 96, 96, PixelFormats.Pbgra32, null);
        pixels.Lock();
        try
        {
            var info = new SKImageInfo(width, height, SKColorType.Bgra8888, SKAlphaType.Premul);
            using var surface = SKSurface.Create(info, pixels.BackBuffer, pixels.BackBufferStride);
            var g = surface.Canvas;
            g.ClipRect(new(x, y, right, bottom));
            g.Clear();
            draw(g);
            surface.Flush();
            pixels.AddDirtyRect(new(x, y, right - x, bottom - y));
        }
        finally { pixels.Unlock(); }
    }
}

/// <summary>Lines and handles that only help with drawing and are never in the picture.</summary>
internal sealed class Feedback(Action<DrawingContext> draw) : FrameworkElement
{
    protected override void OnRender(DrawingContext g) => draw(g);
    protected override HitTestResult? HitTestCore(PointHitTestParameters hit) => null;
}

/// <summary>The pixels round the pointer, enlarged, with the position and the colour under it.</summary>
internal sealed class Lens : FrameworkElement
{
    private const int Pixels = 15;
    public const double Size = 150;
    private readonly WriteableBitmap view = new(Pixels, Pixels, 96, 96, PixelFormats.Bgr32, null);
    private string text = "";

    public Lens()
    {
        (Width, Height, IsHitTestVisible) = (Size, Size + 46, false);
        RenderOptions.SetBitmapScalingMode(this, BitmapScalingMode.NearestNeighbor);
        Effect = null;
    }

    public void Show(Desktop.Frame frame, Pt p)
    {
        var row = new uint[Pixels * Pixels];
        const int half = Pixels / 2;
        for (var y = 0; y < Pixels; y++)
            for (var x = 0; x < Pixels; x++)
            {
                int px = (int)p.X - half + x, py = (int)p.Y - half + y;
                if (px >= 0 && py >= 0 && px < frame.Picture.Width && py < frame.Picture.Height) row[y * Pixels + x] = (uint)frame.Picture.GetPixel(px, py);
            }
        view.WritePixels(new(0, 0, Pixels, Pixels), row, Pixels * 4, 0);
        text = $"{p.X}, {p.Y}\n{frame.ColourAt(p).ToUpperInvariant()}";
        InvalidateVisual();
    }

    protected override void OnRender(DrawingContext g)
    {
        const double all = Size + 4, cell = Size / Pixels;
        var middle = new Point(all / 2, all / 2);
        // A soft shadow, two pixels down.
        for (var i = 1; i <= 10; i++) g.DrawEllipse(null, new Pen(Theme.Solid((uint)(0x24 * (11 - i) / 10)), 1.5), middle with { Y = middle.Y + 2 }, all / 2 + i * 0.7, all / 2 + i * 0.7);
        g.DrawEllipse(Theme.Get("ink"), null, middle, all / 2, all / 2);
        g.PushClip(new EllipseGeometry(middle, Size / 2, Size / 2));
        g.DrawImage(view, new(2, 2, Size, Size));
        g.DrawRectangle(null, new Pen(Theme.Get("ember"), 2), new(2 + Pixels / 2 * cell, 2 + Pixels / 2 * cell, cell, cell));
        g.Pop();
        var label = new FormattedText(text, System.Globalization.CultureInfo.InvariantCulture, FlowDirection.LeftToRight, new Typeface("Consolas"), 11, Brushes.White, VisualTreeHelper.GetDpi(this).PixelsPerDip)
        {
            LineHeight = 15.4, TextAlignment = TextAlignment.Center,
        };
        var box = new Rect((Size - label.Width - 16) / 2, all + 6, label.Width + 16, 15.4 * 2 + 6);
        g.DrawRoundedRectangle(Theme.Solid(0x000000cc), null, box, Theme.RadiusXs, Theme.RadiusXs);
        g.DrawText(label, new(Size / 2, box.Top + 3));
    }
}
