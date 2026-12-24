using System.Runtime.InteropServices;
using DocShot.Core;
using static DocShot.Desktop.Native;

namespace DocShot.Desktop;

/// <summary>What is on the desktop: its monitors and windows, in Windows' own coordinates, where the main monitor starts at 0, 0.</summary>
internal static unsafe class Screen
{
    private static Box From(RECT r) => new(r.Left, r.Top, r.Width, r.Height);

    /// <summary>The rectangle round every monitor.</summary>
    public static Box Whole => new(GetSystemMetrics(76), GetSystemMetrics(77), GetSystemMetrics(78), GetSystemMetrics(79));

    public static Pt Cursor { get { GetCursorPos(out var p); return new(p.X, p.Y); } }

    /// <summary>The part of the monitor under the pointer that the taskbar leaves free.</summary>
    public static Box WorkArea
    {
        get
        {
            GetCursorPos(out var p);
            var info = new MONITORINFO { Size = sizeof(MONITORINFO) };
            return GetMonitorInfoW(MonitorFromPoint(p, 2), ref info) ? From(info.Work) : Whole;
        }
    }

    [UnmanagedCallersOnly] private static int AddMonitor(nint monitor, nint dc, RECT* r, nint list)
    {
        ((List<RECT>)GCHandle.FromIntPtr(list).Target!).Add(*r);
        return 1;
    }

    [UnmanagedCallersOnly] private static int AddWindow(nint window, nint list)
    {
        ((List<nint>)GCHandle.FromIntPtr(list).Target!).Add(window);
        return 1;
    }

    private static List<T> Collect<T>(Action<nint> each)
    {
        var list = new List<T>();
        var handle = GCHandle.Alloc(list);
        try { each(GCHandle.ToIntPtr(handle)); } finally { handle.Free(); }
        return list;
    }

    private static Box Relative(RECT r, Box desktop) => new(r.Left - desktop.X, r.Top - desktop.Y, r.Width, r.Height);

    public static Box[] Monitors(Box desktop) =>
        [.. Collect<RECT>(list => EnumDisplayMonitors(0, 0, &AddMonitor, list)).Select(r => Relative(r, desktop))];

    /// <summary>The windows someone can see and might want to capture, front to back.</summary>
    public static Box[] Windows(Box desktop, nint skip) =>
        [.. Collect<nint>(list => EnumWindows(&AddWindow, list)).Where(w => w != skip).Select(VisibleBounds).OfType<RECT>()
            .Where(r => r.Width >= 20 && r.Height >= 20).Select(r => Relative(r, desktop))];

    private static RECT? VisibleBounds(nint window)
    {
        if (!IsWindowVisible(window) || IsIconic(window)) return null;
        // Cloaked windows count as visible but aren't drawn: other virtual desktops, sleeping Store apps.
        var cloaked = 0;
        DwmGetWindowAttribute(window, 14, &cloaked, 4);
        if (cloaked != 0) return null;
        var name = stackalloc char[64];
        var @class = new string(name, 0, GetClassNameW(window, name, 64));
        var style = (uint)GetWindowLongPtrW(window, GWL_EXSTYLE);
        // Click-through layers, such as a graphics driver's overlay, would hide everything under them.
        if (@class is "Progman" or "WorkerW" || (style & WS_EX_TRANSPARENT) != 0) return null;
        // Small helper windows are skipped, but the taskbar and open menus are worth capturing.
        if ((style & WS_EX_TOOLWINDOW) != 0 && @class is not ("Shell_TrayWnd" or "Shell_SecondaryTrayWnd" or "#32768")) return null;
        // The frame as drawn. GetWindowRect includes an invisible border for resizing.
        RECT r;
        if (DwmGetWindowAttribute(window, 9, &r, sizeof(RECT)) != 0 && !GetWindowRect(window, out r)) return null;
        return r;
    }
}
