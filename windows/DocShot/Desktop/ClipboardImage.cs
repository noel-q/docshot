using System.ComponentModel;
using SkiaSharp;
using static DocShot.Desktop.Native;

namespace DocShot.Desktop;

/// <summary>Puts a picture on the clipboard in the two forms apps look for.</summary>
internal static unsafe class ClipboardImage
{
    /// <summary>What a copy does. Tests put something else here, to leave the real clipboard alone.</summary>
    public static Action<nint, SKBitmap, byte[]> Send { get; set; } = Copy;

    /// <summary>The PNG keeps exact pixels for apps that take it. The bitmap covers everything else, such as Paint.</summary>
    public static void Copy(nint owner, SKBitmap picture, byte[] png)
    {
        var bitmap = Bitmap(picture);
        Open(owner);
        try
        {
            if (!EmptyClipboard()) throw new Win32Exception();
            Put(8, bitmap);
            Put(RegisterClipboardFormatW("PNG"), png);
        }
        finally { CloseClipboard(); }
    }

    /// <summary>Another app can be holding the clipboard for a moment, so this tries for up to half a second.</summary>
    private static void Open(nint owner)
    {
        for (var tries = 0; !OpenClipboard(owner); tries++)
        {
            if (tries == 25) throw new Win32Exception();
            Thread.Sleep(20);
        }
    }

    private static void Put(int format, byte[] bytes)
    {
        var memory = GlobalAlloc(2, (nuint)bytes.Length);
        if (memory == 0) throw new Win32Exception();
        var to = GlobalLock(memory);
        if (to == null) { GlobalFree(memory); throw new Win32Exception(); }
        bytes.CopyTo(new Span<byte>(to, bytes.Length));
        GlobalUnlock(memory);
        // Windows owns the memory once this has worked.
        if (SetClipboardData(format, memory) == 0) { GlobalFree(memory); throw new Win32Exception(); }
    }

    /// <summary>A device-independent bitmap: a 40 byte header, then rows from the bottom up.</summary>
    internal static byte[] Bitmap(SKBitmap picture)
    {
        int stride = picture.Width * 4, height = picture.Height;
        var result = new byte[sizeof(BITMAPINFOHEADER) + stride * height];
        fixed (byte* p = result)
            *(BITMAPINFOHEADER*)p = new() { Size = sizeof(BITMAPINFOHEADER), Width = picture.Width, Height = height, Planes = 1, BitCount = 32, SizeImage = stride * height };
        var pixels = picture.GetPixelSpan();
        for (var y = 0; y < height; y++) pixels.Slice(y * picture.RowBytes, stride).CopyTo(result.AsSpan(sizeof(BITMAPINFOHEADER) + (height - 1 - y) * stride));
        return result;
    }

    /// <summary>Quick rather than small, as it is made on every copy.</summary>
    public static byte[] Png(SKBitmap picture)
    {
        using var pixels = picture.PeekPixels();
        using var data = pixels.Encode(new SKPngEncoderOptions(SKPngEncoderFilterFlags.Sub, 1)) ?? throw new InvalidOperationException("The picture couldn't be made into a PNG");
        return data.ToArray();
    }
}
