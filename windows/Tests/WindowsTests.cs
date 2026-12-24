using DocShot.Core;
using DocShot.Desktop;
using DocShot.Ui;
using SkiaSharp;
using Xunit;

namespace DocShot.Tests;

public class WindowsTests
{
    [Fact] public void A_pin_grows_round_the_pointer_within_limits()
    {
        Box now = new(100, 100, 200, 100);
        Pt about = new(200, 150);
        Assert.Equal(new Box(0, 50, 400, 200), PinWindow.Zoomed(now, 200, 100, about, 2));
        Assert.Equal(1000, PinWindow.Zoomed(now, 200, 100, about, 100).Width);
        Assert.Equal(40, PinWindow.Zoomed(now, 200, 100, about, 0.01).Width);
    }

    [Fact] public void The_clipboard_bitmap_is_bgra_from_the_bottom_up()
    {
        using var picture = Painter.NewBitmap(1, 2);
        picture.SetPixel(0, 0, new(1, 2, 3));
        picture.SetPixel(0, 1, new(4, 5, 6));
        var bitmap = ClipboardImage.Bitmap(picture);
        Assert.Equal([6, 5, 4, 255, 3, 2, 1, 255], bitmap[40..]);
        Assert.Equal([1, 0, 32, 0], bitmap[12..16]);
    }

    [Fact] public void A_picture_survives_being_made_into_a_PNG()
    {
        using var picture = Painter.NewBitmap(3, 1);
        picture.SetPixel(0, 0, SKColors.Red); picture.SetPixel(1, 0, new(1, 2, 3)); picture.SetPixel(2, 0, SKColors.White);
        using var back = SKBitmap.Decode(ClipboardImage.Png(picture));
        for (var x = 0; x < 3; x++) Assert.Equal(picture.GetPixel(x, 0), back.GetPixel(x, 0));
    }

    [Fact] public void The_desktop_can_be_captured()
    {
        using var frame = Frame.Capture(0);
        Assert.Equal(Screen.Whole.Width, frame.Picture.Width);
        Assert.Equal(255, frame.Picture.GetPixel(0, 0).Alpha);
        Assert.NotEmpty(frame.Monitors);
    }
}
