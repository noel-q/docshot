using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using DocShot.Core;
using DocShot.Desktop;

namespace DocShot.Ui;

/// <summary>One pinned picture in its own window. Drag to move, scroll to resize, Ctrl+scroll to fade, double-click to close.</summary>
internal sealed class PinWindow : OwnWindow
{
    private readonly double width, height;
    private readonly Image image;
    private Point? pressed;

    public PinWindow(BitmapSource picture) : base(takesKeyboard: false, seeThrough: true)
    {
        (width, height) = (picture.PixelWidth, picture.PixelHeight);
        image = new() { Source = picture, Stretch = Stretch.Fill, Cursor = Cursors.SizeAll };
        System.Windows.Automation.AutomationProperties.SetName(image, "Pinned screenshot");
        var unpin = new Btn("Unpin", new Ui.Icon(Ui.Icon.Close), _ => Close())
        {
            Width = 24, Height = 24, Margin = new(4), HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Top, Opacity = 0,
        };
        unpin.Background = Theme.Solid(0x000000aa);
        System.Windows.Documents.TextElement.SetForeground(unpin, Brushes.White);
        Content = new Grid { Children = { new Border { BorderThickness = new(1) }.Paint(Border.BorderBrushProperty, "line-strong"), image, unpin } };
        MouseEnter += (_, _) => { unpin.Opacity = 1; unpin.Background = Theme.Solid(0x000000aa); System.Windows.Documents.TextElement.SetForeground(unpin, Brushes.White); };
        MouseLeave += (_, _) => unpin.Opacity = 0;

        image.MouseLeftButtonDown += (_, e) => { if (e.ClickCount == 2) Close(); else pressed = e.GetPosition(this); };
        image.MouseMove += (_, e) =>
        {
            // Windows takes the drag over from here, so a double-click has to get through first.
            if (e.LeftButton != MouseButtonState.Pressed || pressed is not { } from || (e.GetPosition(this) - from).Length <= 3) return;
            pressed = null;
            DragMove();
        };
        image.MouseLeftButtonUp += (_, _) => pressed = null;
        PreviewMouseWheel += (_, e) =>
        {
            var up = e.Delta > 0;
            if (Keyboard.Modifiers.HasFlag(ModifierKeys.Control)) image.Opacity = Math.Clamp(image.Opacity + (up ? 0.1 : -0.1), 0.2, 1);
            else Place(Zoomed(Placed, width, height, Screen.Cursor, up ? 1.1 : 1 / 1.1));
        };
    }

    /// <summary>The window resized round the pointer, so what is being looked at stays put.</summary>
    internal static Box Zoomed(Box now, double width, double height, Pt about, double factor)
    {
        double before = now.Width / width, after = Math.Clamp(before * factor, 0.2, 5);
        double Keep(double start, double at) => at - Math.Round((at - start) * after / before);
        return new(Keep(now.X, about.X), Keep(now.Y, about.Y), Math.Max(1, Math.Round(width * after)), Math.Max(1, Math.Round(height * after)));
    }
}
