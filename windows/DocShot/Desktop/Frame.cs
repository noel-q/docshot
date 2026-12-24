using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using DocShot.Core;
using SkiaSharp;
using static DocShot.Desktop.Native;

namespace DocShot.Desktop;

/// <summary>
/// The frozen desktop and what was on it. All coordinates start at the picture's top left. The drawing code and the screen
/// share one copy of the pixels, as a desktop of two monitors already takes 16 MB.
/// </summary>
public sealed unsafe class Frame : IDisposable
{
    private nint section, bitmap;

    public SKBitmap Picture { get; } = new();
    public BitmapSource Source { get; }
    public required IReadOnlyList<Box> Monitors { get; init; }
    public required IReadOnlyList<Box> Windows { get; init; }
    public required Pt Pointer { get; init; }
    public Box Area => new(0, 0, Picture.Width, Picture.Height);

    /// <summary><c>fill</c> draws the picture, given a GDI drawing surface.</summary>
    public Frame(int width, int height, Action<nint> fill)
    {
        var size = checked(width * height * 4);
        section = CreateFileMappingW(-1, 0, 4, 0, size, 0);
        if (section == 0) throw new Win32Exception();
        var dc = CreateCompatibleDC(0);
        try
        {
            var info = new BITMAPINFOHEADER { Size = sizeof(BITMAPINFOHEADER), Width = width, Height = -height, Planes = 1, BitCount = 32 };
            bitmap = CreateDIBSection(dc, &info, 0, out var bits, section, 0);
            if (bitmap == 0) throw new Win32Exception();
            var old = SelectObject(dc, bitmap);
            try { fill(dc); } finally { GdiFlush(); SelectObject(dc, old); }
            // GDI leaves the fourth byte empty, which would read as see-through.
            foreach (ref var v in MemoryMarshal.Cast<uint, System.Numerics.Vector<uint>>(new Span<uint>(bits, width * height))) v |= new System.Numerics.Vector<uint>(0xFF000000);
            for (var i = width * height / System.Numerics.Vector<uint>.Count * System.Numerics.Vector<uint>.Count; i < width * height; i++) ((uint*)bits)[i] |= 0xFF000000;
            Picture.InstallPixels(new SKImageInfo(width, height, SKColorType.Bgra8888, SKAlphaType.Opaque), (nint)bits, width * 4);
            Picture.SetImmutable();
            Source = Imaging.CreateBitmapSourceFromMemorySection(section, width, height, PixelFormats.Bgr32, width * 4, 0);
            Source.Freeze();
        }
        catch { Free(); throw; }
        finally { DeleteDC(dc); }
    }

    /// <summary>Freezes every monitor. <c>skip</c> is DocShot's own capture window.</summary>
    public static Frame Capture(nint skip)
    {
        var area = Screen.Whole;
        var cursor = Screen.Cursor;
        return new((int)area.Width, (int)area.Height, dc =>
        {
            var screen = GetDC(0);
            try
            {
                if (!BitBlt(dc, 0, 0, (int)area.Width, (int)area.Height, screen, (int)area.X, (int)area.Y, 0x00CC0020)) throw new Win32Exception();
            }
            finally { ReleaseDC(0, screen); }
        })
        {
            Monitors = Screen.Monitors(area), Windows = Screen.Windows(area, skip), Pointer = new(cursor.X - area.X, cursor.Y - area.Y),
        };
    }

    public string ColourAt(Pt p)
    {
        var c = Picture.GetPixel(Math.Clamp((int)p.X, 0, Picture.Width - 1), Math.Clamp((int)p.Y, 0, Picture.Height - 1));
        return Colour.RgbToHex(c.Red, c.Green, c.Blue);
    }

    private void Free()
    {
        if (bitmap != 0) DeleteObject(bitmap);
        if (section != 0) CloseHandle(section);
        bitmap = section = 0;
    }

    public void Dispose()
    {
        Picture.Dispose();
        Free();
        GC.SuppressFinalize(this);
    }

    ~Frame() => Free();
}
