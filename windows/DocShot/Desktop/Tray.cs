using static DocShot.Desktop.Native;

namespace DocShot.Desktop;

/// <summary>The icon by the clock. A click takes a screenshot and a right-click opens the menu.</summary>
internal sealed unsafe class Tray : IDisposable
{
    private const int Callback = 0x8001, Take = 1, Settings = 2, Quit = 3;
    private readonly SystemWindow window;
    private readonly nint icon;
    private string tip = "DocShot";

    /// <summary>The shortcut to show beside the first item.</summary>
    public Func<string> Shortcut { get; init; } = () => "";
    public event Action? TakeOne, OpenSettings, QuitNow;

    public Tray(SystemWindow window)
    {
        this.window = window;
        nint small;
        icon = ExtractIconExW(Environment.ProcessPath!, 0, null, &small, 1) > 0 ? small : 0;
        // Explorer forgets every icon when it restarts, and says so.
        var restarted = RegisterWindowMessageW("TaskbarCreated");
        window.Message += (message, _, l) =>
        {
            if (message == restarted) Add();
            if (message != Callback) return;
            if ((int)l == WM_LBUTTONUP) TakeOne?.Invoke();
            if ((int)l == WM_RBUTTONUP) OpenMenu();
        };
        Add();
    }

    public string Tip { set { tip = value; var d = Data(); Shell_NotifyIconW(1, ref d); } }

    private NOTIFYICONDATA Data() => new()
    {
        Size = System.Runtime.InteropServices.Marshal.SizeOf<NOTIFYICONDATA>(), Window = window.Handle, Id = 1, Flags = 7, CallbackMessage = Callback, Icon = icon, Tip = tip, Info = "", InfoTitle = "",
    };

    private void Add() { var d = Data(); Shell_NotifyIconW(0, ref d); }

    private void OpenMenu()
    {
        var menu = CreatePopupMenu();
        AppendMenuW(menu, 0, Take, Shortcut() is { Length: > 0 } key ? $"Take a screenshot\t{key}" : "Take a screenshot");
        AppendMenuW(menu, 0, Settings, "Settings…");
        AppendMenuW(menu, 0x800, 0, null);
        AppendMenuW(menu, 0, Quit, "Quit DocShot");
        GetCursorPos(out var p);
        // Without this the menu stays open when someone clicks away from it.
        SetForegroundWindow(window.Handle);
        var chosen = TrackPopupMenu(menu, 0x100, p.X, p.Y, 0, window.Handle, 0);
        PostMessageW(window.Handle, 0, 0, 0);
        DestroyMenu(menu);
        if (chosen == Take) TakeOne?.Invoke();
        if (chosen == Settings) OpenSettings?.Invoke();
        if (chosen == Quit) QuitNow?.Invoke();
    }

    public void Dispose() { var d = Data(); Shell_NotifyIconW(2, ref d); }
}
