using System.Runtime.InteropServices;

namespace DocShot.Desktop;

/// <summary>The Windows calls DocShot makes.</summary>
internal static unsafe class Native
{
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
    [StructLayout(LayoutKind.Sequential)] public struct RECT
    {
        public int Left, Top, Right, Bottom;
        public readonly int Width => Right - Left;
        public readonly int Height => Bottom - Top;
    }
    [StructLayout(LayoutKind.Sequential)] public struct MONITORINFO { public int Size; public RECT Monitor, Work; public uint Flags; }
    [StructLayout(LayoutKind.Sequential)] public struct BITMAPINFOHEADER
    {
        public int Size, Width, Height; public short Planes, BitCount; public int Compression, SizeImage, XPels, YPels, ClrUsed, ClrImportant;
    }
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] public struct NOTIFYICONDATA
    {
        public int Size; public nint Window; public int Id, Flags, CallbackMessage; public nint Icon;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string Tip;
        public int State, StateMask;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string Info;
        public int Version;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 64)] public string InfoTitle;
        public int InfoFlags; public Guid Item; public nint BalloonIcon;
    }

    public const int GWL_STYLE = -16, GWL_EXSTYLE = -20;
    public const uint WS_POPUP = 0x80000000, WS_CLIPCHILDREN = 0x02000000, WS_VISIBLE = 0x10000000;
    public const uint WS_EX_TOOLWINDOW = 0x80, WS_EX_APPWINDOW = 0x40000, WS_EX_NOACTIVATE = 0x08000000, WS_EX_TRANSPARENT = 0x20;
    public const uint SWP_NOACTIVATE = 0x10, SWP_SHOWWINDOW = 0x40, SWP_FRAMECHANGED = 0x20;
    public const int WM_HOTKEY = 0x312, WM_MOUSEACTIVATE = 0x21, WM_DPICHANGED = 0x2E0, WM_LBUTTONUP = 0x202, WM_RBUTTONUP = 0x205, WM_CONTEXTMENU = 0x7B;
    public const int MA_NOACTIVATE = 3;

    [DllImport("user32")] public static extern int GetSystemMetrics(int index);
    [DllImport("user32")] public static extern bool GetCursorPos(out POINT p);
    [DllImport("user32")] public static extern nint MonitorFromPoint(POINT p, int flags);
    [DllImport("user32")] public static extern bool GetMonitorInfoW(nint monitor, ref MONITORINFO info);
    [DllImport("user32")] public static extern bool EnumDisplayMonitors(nint dc, nint clip, delegate* unmanaged<nint, nint, RECT*, nint, int> each, nint data);
    [DllImport("user32")] public static extern bool EnumWindows(delegate* unmanaged<nint, nint, int> each, nint data);
    [DllImport("user32")] public static extern bool IsWindowVisible(nint window);
    [DllImport("user32")] public static extern bool IsIconic(nint window);
    [DllImport("user32")] public static extern int GetClassNameW(nint window, char* name, int length);
    [DllImport("user32")] public static extern nint GetWindowLongPtrW(nint window, int index);
    [DllImport("user32")] public static extern nint SetWindowLongPtrW(nint window, int index, nint value);
    [DllImport("user32")] public static extern bool GetWindowRect(nint window, out RECT r);
    [DllImport("user32")] public static extern bool SetWindowPos(nint window, nint after, int x, int y, int width, int height, uint flags);
    [DllImport("user32")] public static extern bool ShowWindow(nint window, int how);
    [DllImport("user32")] public static extern nint GetForegroundWindow();
    [DllImport("user32")] public static extern bool SetForegroundWindow(nint window);
    [DllImport("user32")] public static extern bool AllowSetForegroundWindow(int process);
    [DllImport("dwmapi")] public static extern int DwmGetWindowAttribute(nint window, int attribute, void* value, int size);

    [DllImport("user32")] public static extern nint GetDC(nint window);
    [DllImport("user32")] public static extern int ReleaseDC(nint window, nint dc);
    [DllImport("gdi32")] public static extern nint CreateCompatibleDC(nint dc);
    [DllImport("gdi32")] public static extern bool DeleteDC(nint dc);
    [DllImport("gdi32", SetLastError = true)] public static extern nint CreateDIBSection(nint dc, BITMAPINFOHEADER* info, int usage, out void* bits, nint section, int offset);
    [DllImport("gdi32")] public static extern nint SelectObject(nint dc, nint item);
    [DllImport("gdi32")] public static extern bool DeleteObject(nint item);
    [DllImport("gdi32", SetLastError = true)] public static extern bool BitBlt(nint dc, int x, int y, int width, int height, nint from, int fromX, int fromY, uint how);
    [DllImport("gdi32")] public static extern bool GdiFlush();
    [DllImport("kernel32", SetLastError = true)] public static extern nint CreateFileMappingW(nint file, nint security, int protect, int high, int low, nint name);
    [DllImport("kernel32")] public static extern bool CloseHandle(nint handle);

    [DllImport("user32", SetLastError = true)] public static extern bool OpenClipboard(nint owner);
    [DllImport("user32")] public static extern bool CloseClipboard();
    [DllImport("user32", SetLastError = true)] public static extern bool EmptyClipboard();
    [DllImport("user32", SetLastError = true)] public static extern nint SetClipboardData(int format, nint memory);
    [DllImport("user32", CharSet = CharSet.Unicode)] public static extern int RegisterClipboardFormatW(string name);
    [DllImport("kernel32", SetLastError = true)] public static extern nint GlobalAlloc(int flags, nuint size);
    [DllImport("kernel32")] public static extern nint GlobalFree(nint memory);
    [DllImport("kernel32", SetLastError = true)] public static extern void* GlobalLock(nint memory);
    [DllImport("kernel32")] public static extern bool GlobalUnlock(nint memory);

    [DllImport("user32", SetLastError = true)] public static extern bool RegisterHotKey(nint window, int id, uint modifiers, uint key);
    [DllImport("user32")] public static extern bool UnregisterHotKey(nint window, int id);
    [DllImport("user32")] public static extern int ToUnicode(uint key, uint scan, byte* state, char* text, int length, uint flags);
    [DllImport("user32")] public static extern uint MapVirtualKeyW(uint code, uint type);
    [DllImport("user32")] public static extern short VkKeyScanW(ushort letter);
    [DllImport("dwmapi")] public static extern int DwmSetWindowAttribute(nint window, int attribute, int* value, int size);

    [DllImport("shell32", CharSet = CharSet.Unicode)] public static extern bool Shell_NotifyIconW(int message, ref NOTIFYICONDATA data);
    [DllImport("shell32", CharSet = CharSet.Unicode)] public static extern int ExtractIconExW(string file, int index, nint* large, nint* small, int count);
    [DllImport("user32", CharSet = CharSet.Unicode)] public static extern int RegisterWindowMessageW(string name);
    [DllImport("user32")] public static extern nint CreatePopupMenu();
    [DllImport("user32")] public static extern bool DestroyMenu(nint menu);
    [DllImport("user32", CharSet = CharSet.Unicode)] public static extern bool AppendMenuW(nint menu, uint flags, nuint id, string? text);
    [DllImport("user32")] public static extern int TrackPopupMenu(nint menu, uint flags, int x, int y, int reserved, nint window, nint rect);
    [DllImport("user32")] public static extern bool PostMessageW(nint window, int message, nint w, nint l);
}
