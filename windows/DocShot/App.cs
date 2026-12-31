using System.IO;
using System.IO.Pipes;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using DocShot.Core;
using DocShot.Desktop;
using DocShot.Ui;
using Geometry = DocShot.Core.Geometry;
using Microsoft.Win32;
using SkiaSharp;

namespace DocShot;

/// <summary><c>Region</c> picks and finishes, <c>Edit</c> keeps the region open, and <c>Monitor</c> takes the one under the pointer at once.</summary>
public enum CaptureMode { Region, Edit, Monitor }
public enum CardAction { Copy, Save, Edit, Pin, Again, Close, Settings }

/// <summary>Ties a capture to what happens after it.</summary>
internal sealed class App
{
    /// <summary>Kept apart from the Tauri version, so both can be used on one PC.</summary>
    public const string DataFolder = "io.github.noel-q.docshot-cs";
    private const string Name = "DocShotCs";

    private readonly Settings settings = Settings.Load();
    private readonly SystemWindow system = new();
    private readonly Shortcuts shortcuts;
    private readonly Tray tray;
    private readonly CaptureScreen screen;
    private readonly CardsWindow cards;
    /// <summary>The last drawings, from a finished or cancelled capture, for bringing back onto a new one.</summary>
    private IReadOnlyList<Mark> lastMarks = [];
    /// <summary>The capture behind each card still up.</summary>
    private readonly Dictionary<string, Capture> captures = [];
    /// <summary>The card whose capture is open again. It comes back if that is cancelled.</summary>
    private string? reopened;
    private bool starting;
    private int nextCard = 1;
    /// <summary>The window that was in use, which gets the keyboard back.</summary>
    private nint previous;
    /// <summary>Where cards go: the monitor that was in use.</summary>
    private Box corner;

    [STAThread]
    private static void Main(string[] args)
    {
        using var only = new Mutex(true, @"Local\" + Name, out var first);
        if (!first) { AskRunning(args); return; }
        var application = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        // Everything here starts before the message loop does, and still has to carry on on this thread.
        SynchronizationContext.SetSynchronizationContext(new DispatcherSynchronizationContext(application.Dispatcher));
        var app = new App();
        _ = app.Listen();
        application.Run();
        app.tray.Dispose();
    }

    private App()
    {
        Theme.Follow(settings);
        try { startUp.Repair(); } catch (Exception e) when (e is UnauthorizedAccessException or IOException or System.Security.SecurityException) { Log.Write(e.Message); }
        shortcuts = new(system);
        screen = new(settings, (capture, marks) => Try(() => Ended(capture, marks)));
        cards = new(settings);
        screen.Show();
        screen.Park();
        cards.Show();
        cards.Vanish();
        cards.Act += (id, action) => Try(() => After(action, id, fromCard: true));
        cards.Hovered += held => shortcuts.Card = held;
        cards.OpenSettings += OpenSettings;
        cards.KeyboardFreed += GiveBackKeyboard;
        shortcuts.Pressed += command =>
        {
            switch (command)
            {
                case Command.TakeRegion or Command.TakeRegionToo: Take(CaptureMode.Region); break;
                case Command.TakeAndDraw: Take(CaptureMode.Edit); break;
                case Command.TakeMonitor: Take(CaptureMode.Monitor); break;
                default: cards.Key(CardsWindow.ActionOf(command)); break;
            }
        };
        trim.Tick += (_, _) => Trim();

        tray = new(system) { Shortcut = WorkingShortcut };
        tray.TakeOne += () => Take(CaptureMode.Region);
        tray.OpenSettings += OpenSettings;
        tray.QuitNow += Application.Current.Shutdown;
        void Tip() => tray.Tip = WorkingShortcut() is { Length: > 0 } key ? $"DocShot (C#): press {key}" : "DocShot (C#): click for a screenshot";
        shortcuts.Changed += Tip;
        settings.Changed += () => { shortcuts.Keys = settings.Keys; Tip(); };
        shortcuts.Keys = settings.Keys;
        Tip();
    }

    /// <summary>The first shortcut for a region that no other app has.</summary>
    private string WorkingShortcut()
    {
        foreach (var c in new[] { Command.TakeRegion, Command.TakeRegionToo }) if (settings.Keys[c] is { } key && !shortcuts.IsTaken(c)) return key.ToString();
        return "";
    }

    private SettingsWindow? settingsWindow;
    private readonly StartUp startUp = new();

    private void OpenSettings()
    {
        if (settingsWindow is null)
        {
            settingsWindow = new(settings, shortcuts, startUp);
            settingsWindow.Closed += (_, _) => settingsWindow = null;
            settingsWindow.Show();
        }
        if (settingsWindow.WindowState == WindowState.Minimized) settingsWindow.WindowState = WindowState.Normal;
        settingsWindow.Activate();
    }

    // One copy at a time

    /// <summary><c>DocShotCs --capture</c> asks the running one for a screenshot.</summary>
    private static void AskRunning(string[] args)
    {
        if (args.Length == 0) return;
        try
        {
            using var pipe = new NamedPipeClientStream(".", Name, PipeDirection.Out, PipeOptions.CurrentUserOnly);
            pipe.Connect(2000);
            // Windows only lets the running one come to the front if the one in use says so.
            Native.AllowSetForegroundWindow(-1);
            using var writer = new StreamWriter(pipe);
            writer.Write(args[0]);
        }
        catch (Exception e) when (e is IOException or TimeoutException or UnauthorizedAccessException) { }
    }

    private async Task Listen()
    {
        while (true)
        {
            try
            {
                using var pipe = new NamedPipeServerStream(Name, PipeDirection.In, 1, PipeTransmissionMode.Byte, PipeOptions.Asynchronous | PipeOptions.CurrentUserOnly);
                await pipe.WaitForConnectionAsync();
                using var reader = new StreamReader(pipe);
                var asked = new char[32];
                CaptureMode? mode = new string(asked, 0, await reader.ReadBlockAsync(asked)) switch
                {
                    "--capture" => CaptureMode.Region, "--capture=edit" => CaptureMode.Edit, "--capture=monitor" => CaptureMode.Monitor, _ => null,
                };
                if (mode is { } m) Take(m);
            }
            catch (IOException) { await Task.Delay(200); }
        }
    }

    // Captures

    private static async void Try(Func<Task> act)
    {
        try { await act(); }
        catch (Exception e) { Log.Write(e.ToString()); MessageBox.Show(e.Message, "DocShot", MessageBoxButton.OK, MessageBoxImage.Error); }
    }

    private void Take(CaptureMode mode)
    {
        if (screen.Active || starting) return;
        starting = true;
        Log.Restart();
        Try(async () =>
        {
            try
            {
                var frame = await Task.Run(() => Frame.Capture(screen.Hwnd));
                frames.Add(frame);
                corner = Screen.WorkArea;
                RememberInUse();
                Log.Write("frozen");
                if (mode == CaptureMode.Monitor)
                {
                    var region = frame.Monitors.Where(m => Geometry.Contains(m, frame.Pointer)).DefaultIfEmpty(frame.Area).First();
                    await Finished(new(FinishAction.Copy, Painter.Flatten(frame.Picture, [], region), frame, new([], [], [], region), region));
                    return;
                }
                screen.Open(frame, lastMarks, keepRegion: mode == CaptureMode.Edit);
                await Reveal();
            }
            finally { starting = false; }
        });
    }

    private async Task Reveal()
    {
        cards.Capturing = true;
        await screen.Reveal();
        Log.Write("shown");
    }

    /// <summary>Notes which app has the keyboard, so it can have it back. DocShot's own windows never count.</summary>
    private void RememberInUse()
    {
        var now = Native.GetForegroundWindow();
        if (now != cards.Hwnd && now != screen.Hwnd) previous = now;
    }

    private void GiveBackKeyboard() { if (previous != 0) Native.SetForegroundWindow(previous); }

    /// <summary>With <c>cardNext</c> the keyboard is about to go to a card, so it isn't given back in between.</summary>
    private void Conceal(bool cardNext)
    {
        // Only while DocShot still has the keyboard: if someone has moved on, they stay where they went.
        var mine = Native.GetForegroundWindow() == screen.Hwnd;
        if (mine && !cardNext) GiveBackKeyboard();
        screen.Park();
        cards.Capturing = false;
    }

    private async Task Ended(Capture? capture, IReadOnlyList<Mark> marks)
    {
        if (marks.Count > 0) lastMarks = marks;
        settings.Save();
        var old = reopened;
        reopened = null;
        var takes = settings.CardTakesKeyboard && (capture is not null || old is not null);
        Conceal(takes);
        if (capture is not null)
        {
            var finished = Finished(capture);
            if (old is not null) Discard(old);
            await finished;
        }
        else if (old is not null)
        {
            cards.Show(old);
            if (takes) cards.TakeKeyboard();
        }
        Tidy();
    }

    /// <summary>Every frozen desktop still in memory.</summary>
    private readonly HashSet<Frame> frames = [];

    /// <summary>Frees those that no card can open again.</summary>
    private void Tidy()
    {
        foreach (var frame in frames.Where(f => f != screen.Frame && captures.Values.All(c => c.Frame != f)).ToList()) { frames.Remove(frame); frame.Dispose(); }
        trim.Stop();
        trim.Start();
    }

    /// <summary>
    /// WPF frees a picture only when the garbage collector runs, and it doesn't run by itself, as it can't see how big they
    /// are. So it is asked to, once things have been quiet for a moment.
    /// </summary>
    private readonly DispatcherTimer trim = new() { Interval = TimeSpan.FromSeconds(1) };

    private void Trim()
    {
        trim.Stop();
        if (screen.Active || starting) return;
        GC.Collect();
        GC.WaitForPendingFinalizers();
        GC.Collect(GC.MaxGeneration, GCCollectionMode.Aggressive);
    }

    private async Task Finished(Capture capture)
    {
        var id = $"card-{nextCard++}";
        captures[id] = capture;
        var copies = capture.Action == FinishAction.Copy || (settings.CopyAutomatically && capture.Action == FinishAction.Finish);
        CardAction? action = copies ? CardAction.Copy : capture.Action switch { FinishAction.Save => CardAction.Save, FinishAction.Pin => CardAction.Pin, _ => null };
        AddCard(id, capture.Image);
        if (settings.CardTakesKeyboard) cards.TakeKeyboard();
        if (action is { } a) await After(a, id); else cards.Say(id, "Not copied", false);
    }

    private void AddCard(string id, SKBitmap image)
    {
        // A small copy is enough, at the screen's own sharpness.
        var scale = screen.Scale;
        var fit = Math.Min(Math.Min(PreviewCard.PictureWidth * scale / image.Width, PreviewCard.PictureHeight * scale / image.Height), 1);
        using var small = Painter.NewBitmap(Math.Max(1, (int)Math.Round(image.Width * fit)), Math.Max(1, (int)Math.Round(image.Height * fit)));
        using (var g = new SKCanvas(small))
            g.DrawBitmap(image, new SKRect(0, 0, small.Width, small.Height), new SKSamplingOptions(SKFilterMode.Linear, SKMipmapMode.Linear));
        cards.Add(id, ToSource(small), small.Width / scale, small.Height / scale, corner);
    }

    private static BitmapSource ToSource(SKBitmap b)
    {
        var source = BitmapSource.Create(b.Width, b.Height, 96, 96, PixelFormats.Bgr32, null, b.GetPixels(), b.ByteCount, b.RowBytes);
        source.Freeze();
        return source;
    }

    /// <summary>Captures being copied or saved, whose pictures are still needed.</summary>
    private readonly HashSet<Capture> busy = [];

    private void Discard(string id)
    {
        cards.Remove(id);
        if (captures.Remove(id, out var capture) && !busy.Contains(capture)) capture.Image.Dispose();
        Tidy();
    }
    /// <summary><c>fromCard</c> is a choice made on the card, which has then done its job and goes.</summary>
    private async Task After(CardAction action, string id, bool fromCard = false)
    {
        if (!captures.TryGetValue(id, out var capture)) return;
        if (action == CardAction.Close) { Discard(id); return; }
        if (action is CardAction.Edit or CardAction.Again)
        {
            if (screen.Active || starting) return;
            cards.Hide(id);
            reopened = id;
            RememberInUse();
            screen.Open(capture.Frame, [], false, (capture.Snapshot, action == CardAction.Edit));
            await Reveal();
            return;
        }
        busy.Add(capture);
        try
        {
            if (action == CardAction.Copy)
            {
                await Task.Run(() => ClipboardImage.Send(system.Handle, capture.Image, ClipboardImage.Png(capture.Image)));
                Log.Write("copied");
                if (fromCard) Discard(id); else cards.Say(id, "", true);
            }
            else if (action == CardAction.Pin)
            {
                Pin(capture);
                cards.Say(id, "", true);
            }
            else if (action == CardAction.Save)
            {
                var saved = await Save(capture.Image);
                if (saved && fromCard) Discard(id); else if (saved) cards.Say(id, "", true);
            }
        }
        catch (Exception e)
        {
            Log.Write(e.ToString());
            cards.Say(id, action == CardAction.Copy ? fromCard ? "Couldn’t copy. Try again" : "Couldn’t copy. Try the Copy button" : action == CardAction.Pin ? "Couldn’t pin. Try again" : "Couldn’t save. Try again", false);
        }
        finally
        {
            busy.Remove(capture);
            if (!captures.ContainsValue(capture)) capture.Image.Dispose();
        }
    }

    private static void Pin(Capture capture)
    {
        var desktop = Screen.Whole;
        var pin = new PinWindow(ToSource(capture.Image));
        pin.Show();
        pin.Place(new(desktop.X + capture.Region.X, desktop.Y + capture.Region.Y, capture.Image.Width, capture.Image.Height));
    }

    /// <summary>False when the person backs out of choosing a file.</summary>
    private async Task<bool> Save(SKBitmap image)
    {
        var dialog = new SaveFileDialog
        {
            FileName = $"DocShot {DateTime.Now:yyyy-MM-dd HH.mm.ss}.png", Filter = "PNG image|*.png", DefaultExt = ".png",
            InitialDirectory = Environment.GetFolderPath(Environment.SpecialFolder.MyPictures),
        };
        RememberInUse();
        var chosen = dialog.ShowDialog(cards) == true;
        // Windows hands the keyboard to the card when the dialog goes, whether it is meant to have it or not.
        if (!settings.CardTakesKeyboard) GiveBackKeyboard();
        if (!chosen) return false;
        await Task.Run(() => File.WriteAllBytes(dialog.FileName, ClipboardImage.Png(image)));
        return true;
    }
}
