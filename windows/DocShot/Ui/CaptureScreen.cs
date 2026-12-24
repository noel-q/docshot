using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Shapes;
using System.Windows.Threading;
using DocShot.Core;
using DocShot.Desktop;
using SkiaSharp;
using static DocShot.Core.Marks;
using Frame = DocShot.Desktop.Frame;
using Geometry = DocShot.Core.Geometry;

namespace DocShot.Ui;

/// <summary>A finished capture, with all it takes to open it again.</summary>
internal sealed record Capture(FinishAction Action, SKBitmap Image, Frame Frame, Snapshot Snapshot, Box Region);

/// <summary>Shows one session: the frozen picture, finished marks and live feedback each on their own layer.</summary>
internal sealed class CaptureScreen : OwnWindow
{
    private readonly Settings settings;
    private readonly Action<Capture?, IReadOnlyList<Mark>> ended;
    private readonly Canvas root = new();
    private readonly Image picture = new() { IsHitTestVisible = false, Stretch = Stretch.Fill };
    private readonly MarkLayer marks = new(), live = new();
    private readonly Feedback shade, handles;
    private readonly Border surface = new() { Background = Brushes.Transparent };
    private readonly Lens lens = new();
    private readonly TextBlock sizeText = Make.Text("", 11, 15.4);
    private readonly Border size;
    private readonly Toolbar toolbar;

    private readonly Grid typing = new() { Visibility = Visibility.Collapsed };
    private readonly Border typingBack = new(), typingEdge = new();
    private readonly TextBox words = new()
    {
        AcceptsReturn = true, Background = Brushes.Transparent, BorderThickness = new(0), FocusVisualStyle = null, MinWidth = 8, TextWrapping = TextWrapping.NoWrap,
        VerticalScrollBarVisibility = ScrollBarVisibility.Hidden, HorizontalScrollBarVisibility = ScrollBarVisibility.Hidden,
    };

    private CaptureSession? session;
    private IReadOnlyList<Mark> drawnMarks = [];
    private Box? drawnDraft;
    private int? drawnTyping;
    private (bool On, Box? Region)? drawnShade;
    private bool queued;

    /// <summary><c>ended</c> gets null when the capture was cancelled, and always gets whatever had been drawn.</summary>
    public CaptureScreen(Settings settings, Action<Capture?, IReadOnlyList<Mark>> ended) : base(takesKeyboard: true, seeThrough: false)
    {
        (this.settings, this.ended) = (settings, ended);
        Focusable = true;
        FocusVisualStyle = null;
        RenderOptions.SetBitmapScalingMode(picture, BitmapScalingMode.NearestNeighbor);
        shade = new(DrawShade);
        handles = new(DrawHandles);
        sizeText.Foreground = Brushes.White;
        sizeText.FontFamily = new("Consolas");
        size = new() { Background = Theme.Solid(0x000000cc), CornerRadius = new(Theme.RadiusXs), Padding = new(8, 3, 8, 3), Child = sizeText, IsHitTestVisible = false };
        toolbar = new(root, () => session, Refresh, settings);
        BuildTyping();
        foreach (var e in new UIElement[] { picture, marks, shade, live, handles, surface, lens, size, typing, toolbar }) root.Children.Add(e);
        Content = root;

        surface.MouseLeftButtonDown += (_, e) =>
        {
            e.Handled = true;
            if (session is not { } s) return;
            if (s.TypingAt is not null) { EndTyping(); return; }
            if (s.Tool == Tool.Eyedropper) { toolbar.Picked(Frame!.ColourAt(At(e))); return; }
            surface.CaptureMouse();
            s.Press(At(e), Mods);
            doubled = e.ClickCount == 2;
            Refresh();
        };
        surface.MouseMove += (_, e) => During(s => s.Move(At(e), Mods));
        surface.MouseLeftButtonUp += (_, e) =>
        {
            During(s => s.Release(At(e), Mods));
            surface.ReleaseMouseCapture();
            if (doubled) During(s => s.EditText(At(e)));
            doubled = false;
        };
        surface.MouseRightButtonUp += (_, e) => During(s => s.Secondary(At(e)));
        PreviewKeyDown += OnKey;
        SizeChanged += (_, _) => { Fit(); if (session is not null) Refresh(); };
    }

    private bool doubled;

    public Frame? Frame { get; private set; }
    public bool Active => session is not null;
    internal CaptureSession? Session => session;
    internal TextBox Field => words;
    internal void Poke() => Refresh();
    internal void StopTyping() => EndTyping();

    private Pt At(MouseEventArgs e)
    {
        var p = e.GetPosition(root);
        return new(Math.Round(p.X * Scale), Math.Round(p.Y * Scale));
    }

    private static Mods Mods
    {
        get
        {
            var m = Keyboard.Modifiers;
            return new(m.HasFlag(ModifierKeys.Shift), m.HasFlag(ModifierKeys.Control), m.HasFlag(ModifierKeys.Alt));
        }
    }

    private void During(Action<CaptureSession> act) { if (session is { } s) { act(s); Refresh(); } }

    /// <summary>With <c>resume</c>, a finished capture carries on, with its region or asking for a new one.</summary>
    public void Open(Frame frame, IReadOnlyList<Mark> previous, bool keepRegion, (Snapshot From, bool Edit)? resume = null)
    {
        Frame = frame;
        picture.Source = frame.Source;
        Fit();
        marks.Clear();
        live.Clear();
        (drawnMarks, drawnDraft, drawnTyping) = ([], null, null);
        session = new(new()
        {
            Desktop = frame.Area, Monitors = frame.Monitors, Windows = frame.Windows, Pointer = frame.Pointer,
            KeepRegion = keepRegion || settings.KeepRegion, Style = settings.Style, Measure = TextPainter.Measure, Previous = previous,
        });
        if (resume is { } r) session.Resume(r.From, r.Edit);
        typing.Visibility = Visibility.Collapsed;
        Draw();
    }

    /// <summary>One picture pixel to one screen pixel, whatever scaling the monitor uses.</summary>
    private void Fit()
    {
        if (Frame is null) return;
        int w = Frame.Picture.Width, h = Frame.Picture.Height;
        (picture.Width, picture.Height) = (w / Scale, h / Scale);
        marks.Fit(w, h, Scale);
        live.Fit(w, h, Scale);
        foreach (var e in new FrameworkElement[] { shade, handles, surface }) (e.Width, e.Height) = (w / Scale, h / Scale);
        drawnMarks = [];
        drawnDraft = null;
        drawnShade = null;
    }

    /// <summary>Lets go of the big pictures until the next capture.</summary>
    private void Forget()
    {
        session = null;
        Frame = null;
        picture.Source = null;
        marks.Clear();
        live.Clear();
        shade.InvalidateVisual();
        handles.InvalidateVisual();
    }

    private void Refresh()
    {
        if (session is { Outcome: { } outcome } done && Frame is { } frame)
        {
            settings.Style = done.Style;
            toolbar.ClosePopover();
            var capture = outcome.Action is { } action ? new Capture(action, Painter.Flatten(frame.Picture, done.Marks, outcome.Region), frame, done.Snapshot(), outcome.Region) : null;
            Forget();
            ended(capture, done.Marks);
            return;
        }
        if (session is null) return;
        if (session.TypingAt is not null && typing.Visibility != Visibility.Visible) BeginTyping(session);
        toolbar.Out = session.Dragging;
        if (queued) return;
        queued = true;
        Dispatcher.BeginInvoke(DispatcherPriority.Render, () => { queued = false; Draw(); });
    }

    // Drawing

    private void Draw()
    {
        if (session is not { } s || Frame is not { } frame) return;
        DrawMarks(s, frame);
        var draft = s.Draft is { } d ? Painter.Reach(d) : (Box?)null;
        if ((draft, drawnDraft) switch { ({ } a, { } b) => Geometry.Union(a, b), var (a, b) => a ?? b } is { } area)
            live.Redraw(area, g => { if (s.Draft is { } m) Painter.DrawMark(g, m, s.Marks, frame.Picture); });
        drawnDraft = draft;
        // It covers the whole desktop, so it is drawn again only when it looks different.
        var shaded = (s.Tool == Tool.Region || s.Region is not null, Shown(s));
        if (shaded != drawnShade) { drawnShade = shaded; shade.InvalidateVisual(); }
        handles.InvalidateVisual();
        if (s.TypingAt is not null) StyleTyping(s);
        surface.Cursor = CursorFor(s);
        ShowSize(s);
        ShowLens(s, frame);
        toolbar.Update(s, Scale);
    }

    /// <summary>Draws again only where marks came, went or changed.</summary>
    private void DrawMarks(CaptureSession s, Frame frame)
    {
        // A text being changed is hidden while the text field stands in for it.
        var hidden = s.TypingOver?.Id;
        if (ReferenceEquals(drawnMarks, s.Marks) && drawnTyping == hidden) return;
        var before = drawnMarks.Where(m => m.Id != drawnTyping).ToList();
        var now = s.Marks.Where(m => m.Id != hidden).ToList();
        var changed = before.Except(now, ReferenceEqualityComparer.Instance).Concat(now.Except(before, ReferenceEqualityComparer.Instance)).Cast<Mark>().ToList();
        // Steps take their numbers from each other.
        if (changed.Any(m => m is StepMark)) changed.AddRange(now.OfType<StepMark>());
        (drawnMarks, drawnTyping) = (s.Marks, hidden);
        if (changed.Count == 0) return;
        var area = changed.Select(Painter.Reach).Aggregate(Geometry.Union);
        // A blur shows what is under it, so it changes when that does.
        foreach (var m in now) if (Obscures(m) && Geometry.Overlaps(Painter.Sampled(m), area)) area = Geometry.Union(area, Painter.Reach(m));
        marks.Redraw(area, g => { foreach (var m in now) if (Geometry.Overlaps(Painter.Reach(m), area)) Painter.DrawMark(g, m, s.Marks, frame.Picture); });
    }

    private Rect Dips(Box r) => new(r.X / Scale, r.Y / Scale, r.Width / Scale, r.Height / Scale);
    private Point Dips(Pt p) => new(p.X / Scale, p.Y / Scale);
    private static Box? Shown(CaptureSession s) => s.Region ?? s.Hover;

    /// <summary>Darkens everything but the region.</summary>
    private void DrawShade(DrawingContext g)
    {
        if (session is not { } s || Frame is null || (s.Tool != Tool.Region && s.Region is null)) return;
        var all = Dips(Frame.Area);
        var dark = Theme.Solid(0x00000059);
        if (Shown(s) is not { } region) { g.DrawRectangle(dark, null, all); return; }
        var r = Dips(region);
        g.DrawRectangle(dark, null, new(0, 0, all.Width, r.Top));
        g.DrawRectangle(dark, null, new(0, r.Bottom, all.Width, Math.Max(0, all.Height - r.Bottom)));
        g.DrawRectangle(dark, null, new(0, r.Top, r.Left, r.Height));
        g.DrawRectangle(dark, null, new(r.Right, r.Top, Math.Max(0, all.Width - r.Right), r.Height));
        g.DrawRectangle(null, new Pen(Theme.Get("ember"), 2), Rect.Inflate(r, 1, 1));
    }

    private void DrawHandles(DrawingContext g)
    {
        if (session is not { } s || Frame is null) return;
        var accent = Theme.Get("ember");
        void Dots(IEnumerable<Pt> at) { foreach (var p in at) g.DrawEllipse(Brushes.White, new Pen(accent, 1.5), Dips(p), 5, 5); }
        if (s is { Tool: Tool.Region, Region: { } region, DrawingRegion: false }) Dots(Geometry.HandlePoints(region).Select(h => h.At));
        if (s.Selected is not { } m || s.TypingAt is not null) return;
        var all = MarkHandles(m);
        if (m is not LineMark)
        {
            var c = Corners(m);
            var dashed = new Pen(accent, 1) { DashStyle = new([4, 3], 0), DashCap = PenLineCap.Flat };
            var outline = new StreamGeometry();
            using (var o = outline.Open()) { o.BeginFigure(Dips(c[0]), false, true); o.PolyLineTo([.. c.Skip(1).Select(Dips)], true, false); }
            g.DrawGeometry(null, dashed, outline);
            if (all.FirstOrDefault(h => h.Handle == Handle.Turn) is { Handle: Handle.Turn, At: var turn })
            {
                // Joined to the nearer side, as the handle moves below a mark at the top of the screen.
                static Pt Middle(Pt a, Pt b) => new((a.X + b.X) / 2, (a.Y + b.Y) / 2);
                Pt top = Middle(c[0], c[1]), bottom = Middle(c[2], c[3]);
                g.DrawLine(new Pen(accent, 1), Dips(Geometry.Distance(top, turn) < Geometry.Distance(bottom, turn) ? top : bottom), Dips(turn));
            }
        }
        Dots(all.Select(h => h.At));
    }

    private static Cursor CursorFor(CaptureSession s)
    {
        var over = s.HandleAt(s.Pointer);
        if (over == Handle.Move) return Cursors.SizeAll;
        if (over is Handle.From or Handle.To) return Cursors.Cross;
        if (s.Turning || over == Handle.Turn) return Cursors.Hand;
        if (over != Handle.None)
        {
            // A turned box's corners point other ways, so the arrow turns with them.
            Handle[] ways = [Handle.N, Handle.NE, Handle.E, Handle.SE, Handle.S, Handle.SW, Handle.W, Handle.NW];
            Cursor[] arrows = [Cursors.SizeNS, Cursors.SizeNESW, Cursors.SizeWE, Cursors.SizeNWSE];
            var turn = s.Tool == Tool.Region || s.Selected is null ? 0 : AngleOf(s.Selected);
            return arrows[(Array.IndexOf(ways, over) + (int)Geometry.Round(turn / (Math.PI / 4))) % 4];
        }
        return s.Tool switch { Tool.Select => Cursors.Arrow, Tool.Text => Cursors.IBeam, _ => Cursors.Cross };
    }

    private void PlaceSize(string text, double x, double y)
    {
        size.Visibility = Visibility.Visible;
        if (sizeText.Text != text)
        {
            sizeText.Text = text;
            // The box round it can otherwise keep the size it had when it was last hidden.
            size.InvalidateMeasure();
        }
        Canvas.SetLeft(size, x);
        Canvas.SetTop(size, y);
    }

    private void ShowSize(CaptureSession s)
    {
        if (s is { Turning: true, Selected: { } m })
            PlaceSize($"{Geometry.Round(AngleOf(m) * 180 / Math.PI) % 360}°", s.Pointer.X / Scale + 16, s.Pointer.Y / Scale + 16);
        else if (Shown(s) is { } r)
        {
            var above = r.Y / Scale - 28;
            PlaceSize($"{r.Width} × {r.Height}", Math.Max(4, r.X / Scale), above > 4 ? above : r.Y / Scale + 6);
        }
        else size.Visibility = Visibility.Collapsed;
    }

    /// <summary>The magnifier shows while a region is being picked, and gets out of the way otherwise.</summary>
    private void ShowLens(CaptureSession s, Frame frame)
    {
        var show = s.Tool == Tool.Eyedropper || (s.Tool == Tool.Region && (s.Region is null || s.DrawingRegion));
        lens.Visibility = show ? Visibility.Visible : Visibility.Collapsed;
        if (!show) return;
        lens.Show(frame, s.Pointer);
        // Flips to the other side of the pointer near an edge of the monitor.
        var m = s.ActiveMonitor;
        const double gap = 20, height = Lens.Size + 46;
        double x = s.Pointer.X / Scale, y = s.Pointer.Y / Scale;
        Canvas.SetLeft(lens, x + gap + Lens.Size > m.Right / Scale ? x - gap - Lens.Size : x + gap);
        Canvas.SetTop(lens, y + gap + height > m.Bottom / Scale ? y - gap - height : y + gap);
    }

    // Typing

    private void BuildTyping()
    {
        // Only the words, with none of the space a text box keeps round them.
        var host = new FrameworkElementFactory(typeof(ScrollViewer), "PART_ContentHost");
        host.SetValue(MarginProperty, new Thickness(-2, 0, -2, 0));
        host.SetValue(PaddingProperty, new Thickness(0));
        words.Template = new(typeof(TextBox)) { VisualTree = host };
        TextBlock.SetLineStackingStrategy(words, LineStackingStrategy.BlockLineHeight);
        var dashes = new Rectangle { StrokeThickness = 1, StrokeDashArray = [3, 3], Margin = new(-5), IsHitTestVisible = false }.Paint(Shape.StrokeProperty, "ember");
        typing.Children.Add(typingBack);
        typing.Children.Add(typingEdge);
        typing.Children.Add(dashes);
        typing.Children.Add(words);
        words.LostKeyboardFocus += (_, e) =>
        {
            if (session?.TypingAt is not null && !toolbar.Contains(e.NewFocus as DependencyObject) && e.NewFocus != this) EndTyping();
        };
    }

    private void BeginTyping(CaptureSession s)
    {
        words.Text = s.TypingOver?.Text ?? "";
        typing.Visibility = Visibility.Visible;
        StyleTyping(s);
        typing.UpdateLayout();
        Keyboard.Focus(words);
        words.SelectAll();
    }

    /// <summary>Makes the text field look like the mark it will become.</summary>
    private void StyleTyping(CaptureSession s)
    {
        var style = s.ShownStyle;
        var pad = TextPadding(style);
        var at = s.TypingAt!.Value;
        var corner = new Pt(at.X - pad, at.Y - pad);
        var angle = s.TypingOver?.Angle ?? 0;
        // Turned about its top left corner, which is the point that stays put as the text grows.
        if (s.TypingOver is { } over) corner = Geometry.Turned(corner, Geometry.Centre(Bounds(over)), angle);
        Canvas.SetLeft(typing, corner.X / Scale);
        Canvas.SetTop(typing, corner.Y / Scale);
        typing.RenderTransform = angle == 0 ? Transform.Identity : new RotateTransform(angle * 180 / Math.PI);
        words.Margin = new(pad / Scale);
        words.FontSize = style.TextSize / Scale;
        words.FontWeight = style.Bold ? FontWeights.Bold : FontWeights.Normal;
        words.FontStyle = style.Italic ? FontStyles.Italic : FontStyles.Normal;
        TextBlock.SetLineHeight(words, style.TextSize * TextPainter.LineHeight / Scale);
        words.Foreground = words.CaretBrush = Theme.Solid(style.Colour);
        var radius = Math.Min(style.TextSize * 0.2, 12) / Scale;
        typingBack.Background = style.TextFill is { } fill ? Theme.Solid(fill) : null;
        typingBack.CornerRadius = new(radius);
        var edge = Math.Max(2, style.TextSize / 14) / 2 / Scale;
        typingEdge.BorderBrush = style.TextBorder is { } border ? Theme.Solid(border) : null;
        (typingEdge.BorderThickness, typingEdge.Margin, typingEdge.CornerRadius) = (new(edge), new(-edge), new(radius + edge));
    }

    private void EndTyping()
    {
        if (session?.TypingAt is null) return;
        session.FinishText(words.Text.Replace("\r\n", "\n").TrimEnd());
        typing.Visibility = Visibility.Collapsed;
        Keyboard.Focus(this);
        Refresh();
    }

    // Keys

    private void OnKey(object sender, KeyEventArgs e)
    {
        if (session is not { } s) return;
        var key = KeyNames.Of(e);
        var mods = Mods;
        if (key == "Escape" && toolbar.ClosePopover()) { e.Handled = true; return; }
        if (s.TypingAt is not null)
        {
            if (Keyboard.FocusedElement is TextBox other && other != words) return;
            // Enter ends the text and Shift+Enter starts a line. Esc keeps what was typed, as on the Mac.
            if (mods.Ctrl && (key is "<" or ">" or "," or ".")) { e.Handled = true; s.ResizeText(key is ">" or "." ? 1 : -1); Refresh(); }
            else if (key == "Escape" || (key == "Enter" && !mods.Shift)) { e.Handled = true; EndTyping(); }
            return;
        }
        // A field in the options owns its keys.
        if (Keyboard.FocusedElement is TextBox) return;
        // Alt would otherwise move the keyboard to a menu that isn't there.
        if (s.Key(key, mods) || key is "Tab" or "Alt") e.Handled = true;
        Refresh();
    }

    // The window

    /// <summary>Puts it in front, once it has been drawn.</summary>
    public async Task Reveal()
    {
        UpdateLayout();
        await Drawn();
        Place(Screen.Whole);
        Native.SetForegroundWindow(Hwnd);
        Activate();
        Keyboard.Focus(this);
        // Only now, as getting the graphics card ready would delay the first picture.
        await Drawn();
        if (Active) Accelerated = true;
    }

    /// <summary>Two frames: one to draw the screen and one to know that it has been.</summary>
    private static Task Drawn()
    {
        var done = new TaskCompletionSource();
        var frames = 0;
        void Next(object? sender, EventArgs e)
        {
            if (++frames < 2) return;
            CompositionTarget.Rendering -= Next;
            done.SetResult();
        }
        CompositionTarget.Rendering += Next;
        return done.Task;
    }

    public void Park()
    {
        Place(Screen.Whole with { X = Away, Y = Away });
        Accelerated = false;
    }
}

/// <summary>Names keys by what they type, whatever the keyboard layout.</summary>
internal static class KeyNames
{
    public static unsafe string Of(KeyEventArgs e)
    {
        var key = e.Key == Key.System ? e.SystemKey : e.Key;
        switch (key)
        {
            case Key.Escape: return "Escape";
            case Key.Enter: return "Enter";
            case Key.Tab: return "Tab";
            case Key.Space: return " ";
            case Key.Delete: return "Delete";
            case Key.Back: return "Backspace";
            case Key.Left: return "ArrowLeft";
            case Key.Right: return "ArrowRight";
            case Key.Up: return "ArrowUp";
            case Key.Down: return "ArrowDown";
            case Key.LeftAlt or Key.RightAlt: return "Alt";
        }
        var code = (uint)KeyInterop.VirtualKeyFromKey(key);
        var state = stackalloc byte[256];
        if (Keyboard.Modifiers.HasFlag(ModifierKeys.Shift)) state[0x10] = 0x80;
        var text = stackalloc char[8];
        // The last flag leaves accents someone is part way through typing alone.
        return Native.ToUnicode(code, Native.MapVirtualKeyW(code, 0), state, text, 8, 4) > 0 ? text[0].ToString() : key.ToString();
    }
}
