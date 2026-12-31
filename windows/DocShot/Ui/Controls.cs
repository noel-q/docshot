using System.Windows;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Effects;

namespace DocShot.Ui;

/// <summary>Small builders for the parts every panel shares.</summary>
internal static class Make
{
    public static StackPanel Stack(Orientation way, double gap, params IEnumerable<UIElement> children)
    {
        var stack = new StackPanel { Orientation = way };
        foreach (var c in children) stack.With(c, gap);
        return stack;
    }

    public static StackPanel Row(double gap, params IEnumerable<UIElement> children) => Stack(Orientation.Horizontal, gap, children);
    public static StackPanel Column(double gap, params IEnumerable<UIElement> children) => Stack(Orientation.Vertical, gap, children);

    /// <summary>Adds a child, with a gap before it unless it is first.</summary>
    public static T With<T>(this T stack, UIElement child, double gap) where T : StackPanel
    {
        if (stack.Children.Count > 0 && child is FrameworkElement e)
        {
            var m = e.Margin;
            e.Margin = stack.Orientation == Orientation.Horizontal ? new(m.Left + gap, m.Top, m.Right, m.Bottom) : new(m.Left, m.Top + gap, m.Right, m.Bottom);
        }
        stack.Children.Add(child);
        return stack;
    }

    public static TextBlock Text(string text, double size = 12, double line = 15.6) => new()
    {
        Text = text, FontSize = size, LineHeight = line, LineStackingStrategy = LineStackingStrategy.BlockLineHeight,
        VerticalAlignment = VerticalAlignment.Center, HorizontalAlignment = HorizontalAlignment.Center, IsHitTestVisible = false,
    };

    /// <summary>The name of a key, under or beside what it does.</summary>
    public static TextBlock KeyName(string key, bool faint = true)
    {
        var t = Text(key, 10, 10);
        // Faded rather than a colour of its own, so it still shows on the accent.
        if (faint) t.Opacity = 0.8;
        return t;
    }

    public static Border Gap() => new Border { Width = 1, Height = 24, Margin = new(4, 0, 4, 0), VerticalAlignment = VerticalAlignment.Center }.Paint(Border.BackgroundProperty, "line-strong");

    /// <summary>A raised panel. Its shadow is on a layer of its own, or the text would be drawn through the effect and go soft.</summary>
    public static Grid Panel(UIElement child, Thickness padding, out Border edge)
    {
        var back = new Border
        {
            CornerRadius = new(Theme.RadiusMd), Effect = new DropShadowEffect { BlurRadius = 24, ShadowDepth = 8, Direction = 270, Opacity = 0.4, Color = Colors.Black },
        }.Paint(Border.BackgroundProperty, "surface");
        edge = new Border { CornerRadius = new(Theme.RadiusMd), BorderThickness = new(1), Padding = padding, Child = child }.Paint(Border.BorderBrushProperty, "line-strong");
        var panel = new Grid { Children = { back, edge } };
        return panel.Paint(TextElement.ForegroundProperty, "ink");
    }
}

/// <summary>A button that never takes the keyboard, so tool keys still work after a click.</summary>
internal sealed class Btn : Border
{
    private bool on, primary, plain, tile;
    private string rest = "ink-muted";

    public event Action<Btn>? Press;

    public Btn(string title, UIElement content, Action<Btn> press)
    {
        Child = content;
        CornerRadius = new(Theme.RadiusSm);
        ToolTip = title;
        AutomationProperties.SetName(this, title);
        if (content is FrameworkElement c) (c.HorizontalAlignment, c.VerticalAlignment) = (HorizontalAlignment.Center, VerticalAlignment.Center);
        Press += press;
        MouseEnter += (_, _) => Show();
        MouseLeave += (_, _) => Show();
        IsEnabledChanged += (_, _) => { Opacity = IsEnabled ? 1 : 0.35; Show(); };
        Show();
    }

    /// <summary>Whether it is switched on, as the tool in use is.</summary>
    public bool On { get => on; set { if (on != value) { on = value; Show(); OnChanged?.Invoke(value); } } }
    public Action<bool>? OnChanged { get; init; }
    /// <summary>The main one of a group.</summary>
    public bool Primary { init { primary = value; Show(); } }
    /// <summary>Shows it is on by itself, so it needs no background.</summary>
    public bool Plain { init { plain = value; Show(); } }
    /// <summary>An icon by itself, in a box that fills with the accent when it is pointed at.</summary>
    public bool Tile { init { tile = value; Outlined = value; CornerRadius = new(8); Show(); } }
    public string Ink { init { rest = value; Show(); } }
    /// <summary>Has a border, for a button that stands by itself on a page.</summary>
    public bool Outlined { init { if (value) { BorderThickness = new(1); CornerRadius = new(Theme.RadiusXs); this.Paint(BorderBrushProperty, "control-edge"); } } }
    /// <summary>Can be reached with Tab and pressed with Space or Enter. Only for ordinary windows, as elsewhere the keys do other things.</summary>
    public bool Reachable { init { Focusable = value; if (value) FocusRing.On(this); } }

    private void Show()
    {
        var over = IsMouseOver && IsEnabled;
        // What is in use, or about to be, has the accent.
        var accent = primary || (on && !plain) || (tile && over);
        var back = accent ? over && !tile ? "ember-hover" : "ember" : over && !on ? "hover" : null;
        if (back is null) Background = Brushes.Transparent; else this.Paint(BackgroundProperty, back);
        this.Paint(TextElement.ForegroundProperty, accent ? "on-accent" : on || over ? "ink" : rest);
        if (tile) this.Paint(BorderBrushProperty, accent ? "ember" : "line-strong");
    }

    public void Click() { if (IsEnabled) Press?.Invoke(this); }

    protected override void OnMouseLeftButtonDown(MouseButtonEventArgs e) { e.Handled = true; CaptureMouse(); if (Focusable) Focus(); }

    protected override void OnKeyDown(KeyEventArgs e)
    {
        if (e.Key is not (Key.Space or Key.Enter) || e.IsRepeat) return;
        e.Handled = true;
        Click();
    }

    protected override void OnMouseLeftButtonUp(MouseButtonEventArgs e)
    {
        e.Handled = true;
        if (!IsMouseCaptured) return;
        var inside = new Rect(RenderSize).Contains(e.GetPosition(this));
        ReleaseMouseCapture();
        if (inside) Click();
    }

    protected override AutomationPeer OnCreateAutomationPeer() => new Peer(this);

    /// <summary>Tells screen readers that this is a button.</summary>
    private sealed class Peer(Btn button) : FrameworkElementAutomationPeer(button), IInvokeProvider
    {
        protected override AutomationControlType GetAutomationControlTypeCore() => AutomationControlType.Button;
        protected override string GetClassNameCore() => "Button";
        public override object? GetPattern(PatternInterface pattern) => pattern == PatternInterface.Invoke ? this : base.GetPattern(pattern);
        public void Invoke() => ((Btn)Owner).Dispatcher.BeginInvoke(((Btn)Owner).Click);
    }
}

/// <summary>The ring round whatever the keyboard is on.</summary>
internal static class FocusRing
{
    public static void On(FrameworkElement e)
    {
        var ring = new FrameworkElementFactory(typeof(Border));
        ring.SetValue(Border.BorderThicknessProperty, new Thickness(2));
        ring.SetValue(Border.CornerRadiusProperty, new CornerRadius(Theme.RadiusXs + 2));
        ring.SetValue(FrameworkElement.MarginProperty, new Thickness(-3));
        ring.SetResourceReference(Border.BorderBrushProperty, "ember");
        e.FocusVisualStyle = new(typeof(Control)) { Setters = { new Setter(Control.TemplateProperty, new ControlTemplate(typeof(Control)) { VisualTree = ring }) } };
    }
}

/// <summary>A dot or chip of a colour, with a ring when it is the one in use.</summary>
internal sealed class Swatch : FrameworkElement
{
    private readonly double radius;
    private Brush? colour;
    private bool ringed;

    public Swatch(double width, double height, double radius, string? hex)
    {
        (Width, Height, this.radius) = (width, height, radius);
        colour = hex is null ? null : Theme.Solid(hex);
    }

    public string? Hex { set { colour = value is null ? null : Theme.Solid(value); InvalidateVisual(); } }
    public bool Ringed { set { ringed = value; InvalidateVisual(); } }

    protected override void OnRender(DrawingContext g)
    {
        var r = new Rect(0, 0, Width, Height);
        if (ringed)
        {
            Rect outer = r, inner = r;
            outer.Inflate(4, 4); inner.Inflate(2, 2);
            g.DrawRoundedRectangle(Theme.Get("rim"), null, outer, radius + 4, radius + 4);
            g.DrawRoundedRectangle(Theme.Get("surface"), null, inner, radius + 2, radius + 2);
        }
        g.DrawRoundedRectangle(colour ?? Theme.Get("surface-raised"), null, r, radius, radius);
        if (colour is null)
        {
            // Crossed out: no colour.
            g.PushClip(new RectangleGeometry(r, radius, radius));
            g.DrawLine(new Pen(Theme.Get("danger"), (Width + Height) * 0.07), new(0, 0), new(Width, Height));
            g.Pop();
        }
        r.Inflate(-0.5, -0.5);
        g.DrawRoundedRectangle(null, new Pen(Theme.Get("control-edge"), 1), r, radius - 0.5, radius - 0.5);
    }
}

/// <summary>A track with a round thumb. Every value from one drag comes with the same group, so it can undo as one change.</summary>
internal sealed class Slider : FrameworkElement
{
    private static int gestures;
    private readonly double min, max, step;
    private readonly Action<double, string> change;
    private readonly bool hue;
    private double value;
    private string group = "";

    public Slider(string name, double min, double max, double step, Action<double, string> change, bool hue = false)
    {
        (this.min, this.max, this.step, this.change, this.hue) = (min, max, step, change, hue);
        (Width, Height, VerticalAlignment) = (84, hue ? 12 : 16, VerticalAlignment.Center);
        AutomationProperties.SetName(this, name);
    }

    public double Value { get => value; set { if (this.value != value) { this.value = value; InvalidateVisual(); } } }

    protected override HitTestResult HitTestCore(PointHitTestParameters hit) => new PointHitTestResult(this, hit.HitPoint);
    public bool Reachable { init { Focusable = value; if (value) FocusRing.On(this); } }

    protected override void OnKeyDown(KeyEventArgs e)
    {
        var by = e.Key switch { Key.Left or Key.Down => -step, Key.Right or Key.Up => step, _ => 0 };
        if (by == 0) return;
        e.Handled = true;
        Value = Math.Clamp(value + by, min, max);
        change(value, $"slider-{++gestures}");
    }

    protected override void OnRender(DrawingContext g)
    {
        var thumb = hue ? 14.0 : 16;
        double w = ActualWidth, h = ActualHeight, x = thumb / 2 + (value - min) / (max - min) * (w - thumb);
        if (hue)
        {
            var colours = new uint[] { 0xff0000ff, 0xffff00ff, 0x00ff00ff, 0x00ffffff, 0x0000ffff, 0xff00ffff, 0xff0000ff };
            var rainbow = new LinearGradientBrush(new([.. colours.Select((c, i) => new GradientStop(Theme.Solid(c).Color, i / 6.0))]), 0);
            g.DrawRoundedRectangle(rainbow, null, new(0, 0, w, h), 6, 6);
            g.DrawEllipse(null, new Pen(Theme.Solid(0x00000088), 1), new(x, h / 2), 7.5, 7.5);
            g.DrawEllipse(null, new Pen(Brushes.White, 2), new(x, h / 2), 6, 6);
            return;
        }
        var track = new Rect(0, h / 2 - 4, w, 8);
        g.DrawRoundedRectangle(Theme.Get("track"), new Pen(Theme.Get("track-edge"), 1), Rect.Inflate(track, -0.5, -0.5), 3.5, 3.5);
        g.PushClip(new RectangleGeometry(track with { Width = x }));
        g.DrawRoundedRectangle(Theme.Get("ember"), null, track, 4, 4);
        g.Pop();
        g.DrawEllipse(Theme.Get("ember"), null, new(x, h / 2), 8, 8);
    }

    private void Take(Point p)
    {
        var part = Math.Clamp((p.X - 8) / (ActualWidth - 16), 0, 1);
        var v = Math.Min(max, min + Math.Round(part * (max - min) / step) * step);
        if (v == value) return;
        Value = v;
        change(v, group);
    }

    protected override void OnMouseLeftButtonDown(MouseButtonEventArgs e)
    {
        e.Handled = true;
        group = $"slider-{++gestures}";
        CaptureMouse();
        Take(e.GetPosition(this));
    }
    protected override void OnMouseMove(MouseEventArgs e) { if (IsMouseCaptured) Take(e.GetPosition(this)); }
    protected override void OnMouseLeftButtonUp(MouseButtonEventArgs e) { e.Handled = true; ReleaseMouseCapture(); }
}

/// <summary>A slider with its name before it and its value after it.</summary>
internal sealed class LabelledSlider : DockPanel
{
    private readonly Func<double, string> format;
    private readonly TextBlock shown;
    private readonly Slider slider;

    /// <summary>With <c>fill</c>, the track takes whatever width is left.</summary>
    public LabelledSlider(string label, (double Min, double Max) limits, double step, Func<double, string> format, Action<double, string> change, bool fill = false, bool reachable = false)
    {
        this.format = format;
        VerticalAlignment = VerticalAlignment.Center;
        var name = Make.Text(label);
        slider = new(label, limits.Min, limits.Max, step, (v, group) => { shown!.Text = format(v); change(v, group); }) { Margin = new(6, 0, 6, 0), Reachable = reachable };
        shown = Make.Text("").Paint(TextBlock.ForegroundProperty, "ink");
        (shown.MinWidth, shown.TextAlignment) = (18, TextAlignment.Left);
        SetDock(name, Dock.Left);
        SetDock(shown, Dock.Right);
        Children.Add(name); Children.Add(shown); Children.Add(slider);
        if (fill) slider.Width = double.NaN;
        else { Margin = new(4, 0, 4, 0); this.Paint(TextElement.ForegroundProperty, "ink-muted"); }
    }

    public void Show(double v) { slider.Value = v; shown.Text = format(v); }
}

/// <summary>A tick box with its label.</summary>
internal sealed class Check : StackPanel
{
    private sealed class Tick : FrameworkElement
    {
        public bool On;
        public Tick() => (Width, Height, VerticalAlignment) = (13, 13, VerticalAlignment.Center);
        protected override void OnRender(DrawingContext g)
        {
            if (!On) { g.DrawRoundedRectangle(Brushes.White, new Pen(Theme.Solid(0x767676ff), 1), new(0.5, 0.5, 12, 12), 2, 2); return; }
            g.DrawRoundedRectangle(Theme.Get("ember"), null, new(0, 0, 13, 13), 2, 2);
            var mark = Geometry.Parse("M2.8 6.6 L5.3 9.2 L10.4 3.6");
            g.DrawGeometry(null, new Pen(Theme.Get("on-accent"), 2), mark);
        }
    }

    private readonly Tick tick;
    private readonly Action<bool> change;

    /// <summary>Setting it only shows it. <c>Flip</c> is what a click does.</summary>
    public bool On { get => tick.On; set { tick.On = value; tick.InvalidateVisual(); } }
    public void Flip() { On = !On; change(On); }

    public Check(string label, bool on, Action<bool> change, bool reachable = false)
    {
        Orientation = Orientation.Horizontal;
        Background = Brushes.Transparent;
        AutomationProperties.SetName(this, label);
        tick = new() { On = on };
        this.With(tick, 8).With(Make.Text(label), 8);
        MouseLeftButtonDown += (_, e) => e.Handled = true;
        this.change = change;
        MouseLeftButtonUp += (_, e) => { e.Handled = true; Flip(); };
        KeyDown += (_, e) => { if (e.Key == Key.Space) { e.Handled = true; Flip(); } };
        Focusable = reachable;
        if (reachable) FocusRing.On(this);
    }
}

/// <summary>A panel by its button, on whichever side has room. A press anywhere else closes it.</summary>
internal sealed class Popover
{
    private readonly Canvas host;
    private FrameworkElement? panel, anchor;

    /// <summary><c>around</c> is what a press outside the panel lands on, when that is more than the host.</summary>
    public Popover(Canvas host, UIElement? around = null)
    {
        this.host = host;
        (around ?? host).PreviewMouseDown += (_, e) =>
        {
            if (panel is not null && e.OriginalSource is DependencyObject at && !Within(at, panel) && !(anchor is not null && Within(at, anchor))) Close();
        };
    }

    public static bool Within(DependencyObject? at, DependencyObject parent)
    {
        for (; at is not null; at = at is Visual ? VisualTreeHelper.GetParent(at) : LogicalTreeHelper.GetParent(at)) if (at == parent) return true;
        return false;
    }

    public bool Open => panel is not null;
    public bool Contains(DependencyObject? at) => panel is not null && Within(at, panel);

    public void Toggle(FrameworkElement by, Func<UIElement> content)
    {
        var same = anchor == by;
        Close();
        if (same) return;
        anchor = by;
        panel = Make.Panel(content(), new(12), out _);
        System.Windows.Controls.Panel.SetZIndex(panel, 5);
        host.Children.Add(panel);
        panel.Measure(new(double.PositiveInfinity, double.PositiveInfinity));
        var a = by.TransformToVisual(host).TransformBounds(new Rect(by.RenderSize));
        Size p = panel.DesiredSize, room = host.RenderSize;
        var left = Math.Max(8, Math.Min(a.Left + a.Width / 2 - p.Width / 2, room.Width - p.Width - 8));
        var top = a.Bottom + 10 + p.Height <= room.Height ? a.Bottom + 10 : Math.Max(8, a.Top - 10 - p.Height);
        Canvas.SetLeft(panel, Math.Round(left));
        Canvas.SetTop(panel, Math.Round(top));
    }

    public void Close()
    {
        if (panel is not null) host.Children.Remove(panel);
        panel = anchor = null;
    }
}
