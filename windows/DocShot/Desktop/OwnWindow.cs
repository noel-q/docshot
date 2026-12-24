using System.Windows;
using System.Windows.Interop;
using System.Windows.Media;
using DocShot.Core;
using static DocShot.Desktop.Native;

namespace DocShot.Desktop;

/// <summary>A bare window of DocShot's own, placed in real pixels: the capture screen, the cards and the pins.</summary>
internal abstract class OwnWindow : Window
{
    /// <summary>Where the capture screen waits. Hidden windows stop drawing; one that is only out of sight does not.</summary>
    protected const double Away = -30000;
    private readonly bool takesKeyboard;

    protected OwnWindow(bool takesKeyboard, bool seeThrough)
    {
        this.takesKeyboard = takesKeyboard;
        Title = "DocShot";
        WindowStyle = WindowStyle.None;
        ResizeMode = ResizeMode.NoResize;
        ShowInTaskbar = false;
        ShowActivated = false;
        Topmost = true;
        AllowsTransparency = seeThrough;
        Background = seeThrough ? Brushes.Transparent : Brushes.Black;
        FontFamily = new(TextPainter.FontFamily);
        FontSize = 12;
        UseLayoutRounding = true;
        (Left, Top, Width, Height) = (Away, Away, 10, 10);
    }

    public nint Hwnd { get; private set; }
    public double Scale => VisualTreeHelper.GetDpi(this).DpiScaleX;

    protected override void OnSourceInitialized(EventArgs e)
    {
        base.OnSourceInitialized(e);
        Hwnd = new WindowInteropHelper(this).Handle;
        // A bare popup has no minimum size, so small pins fit. A tool window stays out of Alt+Tab.
        SetWindowLongPtrW(Hwnd, GWL_STYLE, unchecked((nint)(int)(WS_POPUP | WS_CLIPCHILDREN | WS_VISIBLE)));
        var style = (uint)GetWindowLongPtrW(Hwnd, GWL_EXSTYLE) & ~WS_EX_APPWINDOW | WS_EX_TOOLWINDOW | (takesKeyboard ? 0 : WS_EX_NOACTIVATE);
        SetWindowLongPtrW(Hwnd, GWL_EXSTYLE, (nint)style);
        Accelerated = false;
        HwndSource.FromHwnd(Hwnd)!.AddHook((nint window, int message, nint w, nint l, ref bool handled) =>
        {
            if (message == WM_MOUSEACTIVATE && !takesKeyboard) { handled = true; return MA_NOACTIVATE; }
            return 0;
        });
    }

    /// <summary>
    /// Whether the graphics card draws DocShot's windows. That is what keeps dragging smooth on a big desktop, but its driver holds
    /// well over 100 MB for as long as it is in use, so nothing asks for it while DocShot is only waiting.
    /// </summary>
    protected static bool Accelerated { set => RenderOptions.ProcessRenderMode = value ? RenderMode.Default : RenderMode.SoftwareOnly; }

    /// <summary>Shows it on top, without taking the keyboard.</summary>
    public void Place(Box r) =>
        SetWindowPos(Hwnd, -1, (int)r.X, (int)r.Y, (int)r.Width, (int)r.Height, SWP_NOACTIVATE | SWP_SHOWWINDOW | SWP_FRAMECHANGED);

    public void Vanish() => ShowWindow(Hwnd, 0);

    public Box Placed { get { GetWindowRect(Hwnd, out var r); return new(r.Left, r.Top, r.Width, r.Height); } }
}
