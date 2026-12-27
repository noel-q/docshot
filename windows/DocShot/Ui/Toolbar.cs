using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using DocShot.Core;
using Option = DocShot.Core.Option;
using Style = DocShot.Core.Style;

namespace DocShot.Ui;

/// <summary>The tools, with the options for the tool or mark in use on a second row.</summary>
internal sealed class Toolbar : StackPanel
{
    private static readonly (Tool Tool, string Name, string Icon)[] Tools =
    [
        (Tool.Region, "Region", """<path d="M3 7V3h4M13 3h4v4M17 13v4h-4M7 17H3v-4"/>"""),
        (Tool.Select, "Select", """<path d="M5 3l10 6-4.4 1.2L8 15z"/>"""),
        (Tool.Rectangle, "Rectangle", """<rect x="3" y="5" width="14" height="10"/>"""),
        (Tool.Ellipse, "Ellipse", """<ellipse cx="10" cy="10" rx="7" ry="5.5"/>"""),
        (Tool.Arrow, "Arrow", """<path d="M4 16L16 4M9 4h7v7"/>"""),
        (Tool.Line, "Line", """<path d="M4 16L16 4"/>"""),
        (Tool.Pen, "Pen", """<path d="M3 14c3-9 5-9 6-4s3 5 8-4"/>"""),
        (Tool.Text, "Text", """<path d="M4 6V4h12v2M10 4v12M8 16h4"/>"""),
        (Tool.Step, "Step number", """<circle cx="10" cy="10" r="7"/><path d="M8.5 8L10.5 6.7V13.5"/>"""),
        (Tool.Highlight, "Highlight", """<path d="M6 11l6-7 4 3.5-6 7H6zM3 17h14"/>"""),
        (Tool.Redact, "Redact", """<rect x="3" y="6" width="14" height="8" fill="currentColor"/>"""),
        (Tool.Blur, "Blur (can sometimes be undone; use Redact to hide secrets)", """<path d="M10 3c3 4 5 6 5 9a5 5 0 01-10 0c0-3 2-5 5-9z"/>"""),
        (Tool.Pixelate, "Pixelate (can sometimes be undone; use Redact to hide secrets)", """<path d="M3 3h5v5H3zM12 3h5v5h-5zM8 8h4v4H8zM3 12h5v5H3zM12 12h5v5h-5z"/>"""),
        (Tool.Eyedropper, "Pick a colour from the screen", Icon.Dropper),
    ];

    private readonly Func<CaptureSession?> session;
    private readonly Action changed;
    private readonly Popover popover;
    private readonly StackPanel bar = Make.Row(0), options = Make.Row(0);
    private readonly Grid optionsPanel;
    private readonly List<UIElement> doneGroup = [];
    private readonly List<Action<CaptureSession>> refresh = [];
    private readonly List<Action<Keymap>> labels = [];
    private readonly Settings settings;
    private readonly List<Action<Style>> optionRefresh = [];
    private MarkKind? shownKind;
    /// <summary>Which colour the eyedropper sets.</summary>
    private ColourOption target = ColourOption.Colour;

    public Toolbar(Canvas host, Func<CaptureSession?> session, Action changed, Settings settings)
    {
        (this.session, this.changed, this.settings) = (session, changed, settings);
        popover = new(host);
        optionsPanel = Make.Panel(options, new(8, 4, 8, 4), out _);
        (optionsPanel.MinHeight, optionsPanel.Visibility) = (38, Visibility.Collapsed);
        var barPanel = Make.Panel(bar, new(4), out _);
        barPanel.HorizontalAlignment = optionsPanel.HorizontalAlignment = HorizontalAlignment.Center;
        this.With(barPanel, 6).With(optionsPanel, 6);

        foreach (var (tool, name, icon) in Tools)
        {
            var b = Act(name, new Icon(icon), s =>
            {
                if (tool == Tool.Eyedropper) target = ColourOption.Colour;
                s.SetTool(tool);
            }, Enum.Parse<Command>(tool.ToString()));
            refresh.Add(s => b.On = s.Tool == tool);
            if (tool is Tool.Select or Tool.Pixelate) Gap();
        }
        Gap();
        Btn undo = Act("Undo", new Icon(Icon.Undo), s => s.Undo(), Command.Undo, shown: false), redo = Act("Redo", new Icon(Icon.Redo), s => s.Redo(), Command.Redo, shown: false);
        var back = Act("Bring back the last drawings", new Icon(Icon.Back), s => s.BringBack(), Command.BringBack);
        refresh.Add(s => { undo.IsEnabled = s.CanUndo; redo.IsEnabled = s.CanRedo; Show(back, s.CanBringBack); });
        bar.With(new Btn("Settings", new Icon(Icon.Settings), b => popover.Toggle(b, () => new SettingsPanel(settings))) { Width = 34, Height = 40 }, 2);
        settings.Changed += () => { Do(s => s.KeepRegion = settings.KeepRegion); Relabel(); };
        Act("Cancel this capture", new Icon(Icon.Close), s => s.Cancel());

        doneGroup.Add(Gap());
        void Done(FinishAction action, string name, Command command, bool primary = false)
        {
            var label = Make.Text(name);
            label.FontWeight = FontWeights.SemiBold;
            var b = new Btn(name, Keyed(label, command, faint: !primary), _ => Do(s => s.Finish(action)))
            {
                Height = 40, Padding = new(12, 0, 12, 0), Ink = "ink", Primary = primary,
            };
            labels.Add(keys => b.ToolTip = keys.Titled(name, command));
            bar.With(b, 2);
            doneGroup.Add(b);
        }
        Done(FinishAction.Pin, "Pin", Command.Pin); Done(FinishAction.Save, "Save", Command.Save); Done(FinishAction.Copy, "Copy", Command.Copy, true);
        Relabel();
    }

    private static void Show(UIElement e, bool on) => e.Visibility = on ? Visibility.Visible : Visibility.Collapsed;

    /// <summary>The same thing with its shortcut under it, which follows the settings.</summary>
    private StackPanel Keyed(UIElement content, Command command, bool faint = true)
    {
        var key = Make.KeyName("", faint);
        labels.Add(keys => { key.Text = keys.Label(command); Show(key, key.Text != ""); });
        return Make.Column(1, content, key);
    }

    private void Relabel() { foreach (var l in labels) l(settings.Keys); }

    private Btn Act(string title, UIElement content, Action<CaptureSession> press, Command? command = null, bool shown = true)
    {
        // A long shortcut widens its button rather than being cut off.
        var b = new Btn(title, command is { } c && shown ? Keyed(content, c) : content, _ => Do(press)) { MinWidth = 34, Height = 40, Padding = new(3, 0, 3, 0) };
        if (command is { } k) labels.Add(keys => b.ToolTip = keys.Titled(title, k));
        bar.With(b, 2);
        return b;
    }

    private Border Gap() { var g = Make.Gap(); bar.With(g, 2); return g; }

    public bool Contains(DependencyObject? at) => Popover.Within(at, this) || popover.Contains(at);

    /// <summary>True when there was a panel to close.</summary>
    public bool ClosePopover()
    {
        var open = popover.Open;
        popover.Close();
        return open;
    }

    /// <summary>The eyedropper found a colour.</summary>
    public void Picked(string colour)
    {
        var option = target;
        target = ColourOption.Colour;
        Do(s => { s.SetStyle(x => x.With(option, colour)); s.LeaveEyedropper(); });
    }

    /// <summary>Out of the way during a drag. Set at once, not with the next frame, or a quick click would go through it.</summary>
    public bool Out { set { Opacity = value ? 0 : 1; IsHitTestVisible = !value; } }

    private void Do(Action<CaptureSession> press) { if (session() is { } s) { press(s); changed(); } }
    private void Set(Func<Style, Style> change, string? group = null) => Do(s => s.SetStyle(change, group));

    private void BuildOptions(MarkKind? kind)
    {
        popover.Close();
        optionRefresh.Clear();
        options.Children.Clear();
        foreach (var option in kind is { } k ? Styles.Options(k) : [])
        {
            if (options.Children.Count > 0) options.With(Make.Gap(), 2);
            var controls = Control(option, kind!.Value);
            foreach (var c in controls) options.With(c, 2);
            optionRefresh.Add(style => { foreach (var c in controls) c.IsEnabled = Styles.Applies(option, kind.Value, style); });
            foreach (var c in controls) if (c is LabelledSlider) c.IsEnabledChanged += (_, _) => c.Opacity = c.IsEnabled ? 1 : 0.35;
        }
        Show(optionsPanel, options.Children.Count > 0);
    }

    private static TextBlock Letter(string text, bool bold = true)
    {
        var t = Make.Text(text);
        if (bold) t.FontWeight = FontWeights.Bold; else t.FontStyle = FontStyles.Italic;
        return t;
    }

    private Btn Choice(string title, UIElement content, Func<Style, bool> on, Func<Style, Style> set)
    {
        var b = new Btn(title, content, _ => Set(set)) { MinWidth = 30, Height = 28, Padding = new(8, 0, 8, 0) };
        optionRefresh.Add(s => b.On = on(s));
        return b;
    }

    private Btn Toggle(string title, UIElement content, Func<Style, bool> on, Func<Style, bool, Style> set)
    {
        var b = new Btn(title, content, _ => Do(s => { var next = !on(s.ShownStyle); s.SetStyle(x => set(x, next)); })) { MinWidth = 30, Height = 28, Padding = new(8, 0, 8, 0) };
        optionRefresh.Add(s => b.On = on(s));
        return b;
    }

    private static Icon Line(string dash) => new($"""<path d="M2 10h16" stroke-width="2.4" {dash}/>""");

    private FrameworkElement[] Control(Option option, MarkKind kind)
    {
        switch (option)
        {
            case Option.Colour:
                return [ColourButton(ColourOption.Colour, "Any colour", ""), .. ColourPicker.Usual.Select(c =>
                {
                    var dot = new Swatch(16, 16, 8, c.Hex);
                    var b = new Btn(c.Name, dot, _ => Set(s => s with { Colour = c.Hex })) { Width = 24, Height = 28, Plain = true, OnChanged = on => dot.Ringed = on };
                    optionRefresh.Add(s => b.On = s.Colour == c.Hex);
                    return b;
                })];
            case Option.Fill: return [ColourButton(ColourOption.Fill, "Fill", "Fill")];
            case Option.TextFill: return [ColourButton(ColourOption.TextFill, "Fill behind the text", "Fill")];
            case Option.TextBorder: return [ColourButton(ColourOption.TextBorder, "Border round the text", "Border")];
            case Option.Shadow: return [Toggle("Shadow", Make.Text("Shadow"), s => s.Shadow, (s, on) => s with { Shadow = on })];
            case Option.TextStyle:
                return [Toggle("Bold", Letter("B"), s => s.Bold, (s, on) => s with { Bold = on }), Toggle("Italic", Letter("I", false), s => s.Italic, (s, on) => s with { Italic = on })];
            case Option.Shape:
                Btn Shape(ShapeStyle v, string title, string name, string icon) =>
                    Choice(title, Make.Row(5, new Icon(icon), Make.Text(name)), s => s.Shape == v, s => s with { Shape = v });
                return
                [
                    Shape(ShapeStyle.Outline, "Outline", "Outline", """<rect x="3" y="5" width="14" height="10" rx="1"/>"""),
                    Shape(ShapeStyle.Filled, "Filled", "Filled", """<rect x="3" y="5" width="14" height="10" rx="1" fill="currentColor"/>"""),
                    Shape(ShapeStyle.Both, "Outline and fill", "Both", """<rect x="3" y="5" width="14" height="10" rx="1"/><path d="M6.5 8.5h7v3h-7z" fill="currentColor"/>"""),
                ];
            case Option.Dash:
                Btn Dashes(Dash v, string title, string dash) => Choice(title, Line(dash), s => s.Dash == v, s => s with { Dash = v });
                return
                [
                    Dashes(Dash.Solid, "Solid line", ""), Dashes(Dash.Dash, "Dashed line", """stroke-linecap="butt" stroke-dasharray="4.4 1.4" """),
                    Dashes(Dash.Dot, "Dotted line", """stroke-dasharray="0 4" """), Dashes(Dash.DashDot, "Dash and dot line", """stroke-linecap="butt" stroke-dasharray="6 2 2 2" """),
                ];
            case Option.Heads:
                Btn Head(Heads v, string title, string icon) => Choice(title, new Icon(icon), s => s.Heads == v, s => s with { Heads = v });
                return
                [
                    Head(Heads.End, "Solid arrowhead", """<path d="M2 10h9"/><path d="M11 6l7 4-7 4z" fill="currentColor"/>"""),
                    Head(Heads.Both, "Arrowhead at both ends", """<path d="M7 10h6"/><path d="M13 6.5l5 3.5-5 3.5zM7 6.5L2 10l5 3.5z" fill="currentColor"/>"""),
                    Head(Heads.Open, "Open arrowhead", """<path d="M2 10h16M12 5l6 5-6 5"/>"""),
                ];
            case Option.StepLabels:
                return
                [
                    Choice("Numbers", Letter("1 2"), s => s.StepLabels == StepLabels.Numbers, s => s with { StepLabels = StepLabels.Numbers }),
                    Choice("Letters", Letter("A B"), s => s.StepLabels == StepLabels.Letters, s => s with { StepLabels = StepLabels.Letters }),
                ];
            case Option.Width: return [Number(NumberOption.Width, kind == MarkKind.Step ? "Size" : "Thickness", Command.Smaller, Command.Bigger)];
            case Option.Corner: return [Number(NumberOption.Corner, "Corners")];
            case Option.TextSize: return [Number(NumberOption.TextSize, "Size", Command.TextSmaller, Command.TextBigger)];
            default: return [Number(NumberOption.Strength, "Strength", Command.Smaller, Command.Bigger)];
        }
    }

    private LabelledSlider Number(NumberOption option, string label, Command? less = null, Command? more = null)
    {
        var s = new LabelledSlider(label, Styles.Limits(option), 1, v => v.ToString("0"), (v, group) => Set(x => x.With(option, v), group));
        if (less is { } l && more is { } m && settings.Keys[l] is { } down && settings.Keys[m] is { } up) s.ToolTip = $"{label} ({down} and {up})";
        optionRefresh.Add(style => s.Show(style.Get(option)));
        return s;
    }

    private Btn ColourButton(ColourOption option, string title, string label)
    {
        var chip = new Swatch(22, 18, 5, "#000000");
        var parts = new List<UIElement> { chip };
        if (label != "") parts.Add(Make.Text(label));
        parts.Add(new Icon(Icon.Chevron, 10, 2.4));
        var none = option is ColourOption.TextFill or ColourOption.TextBorder;
        var b = new Btn(title, Make.Row(6, parts), anchor => popover.Toggle(anchor, () =>
        {
            var style = session()!.ShownStyle;
            // Opacity goes with whichever colour does the filling.
            var fills = option == ColourOption.Fill || (option == ColourOption.Colour && style.Shape == ShapeStyle.Filled && shownKind is { } k && Styles.Options(k).Contains(Option.Shape));
            return new ColourPicker(new()
            {
                Value = style.Get(option), AllowNone = none, PickTitle = settings.Keys.Titled("Pick from the screen", Command.Eyedropper),
                Change = (value, group) => { if (value is not null || none) Set(s => s.With(option, value), group); },
                Pick = () => { target = option; popover.Close(); Do(s => s.SetTool(Tool.Eyedropper)); },
                Opacity = fills ? (style.FillOpacity, (v, group) => Set(s => s with { FillOpacity = v }, group)) : null,
            });
        })) { Height = 28, Padding = new(6, 0, 6, 0) };
        optionRefresh.Add(s => chip.Hex = s.Get(option));
        return b;
    }

    /// <summary>Top centre of the active monitor, or beside an open region with its finishing buttons added.</summary>
    public void Update(CaptureSession s, double scale)
    {
        foreach (var r in refresh) r(s);
        if (s.StyledKind != shownKind) { shownKind = s.StyledKind; BuildOptions(shownKind); }
        foreach (var r in optionRefresh) r(s.ShownStyle);
        var region = s.DrawingRegion ? null : s.Region;
        foreach (var e in doneGroup) Show(e, region is not null);
        // Moving it mid-drag would slide it under the pointer, and an open panel would come away from its button.
        if (s.Dragging || popover.Open) return;
        Measure(new(double.PositiveInfinity, double.PositiveInfinity));
        double w = DesiredSize.Width, h = DesiredSize.Height;
        var m = s.ActiveMonitor;
        if (region is { } r0) foreach (var x in s.Setup.Monitors) if (Geometry.Contains(x, Geometry.Centre(r0))) { m = x; break; }
        double screenLeft = m.X / scale, screenTop = m.Y / scale, screenRight = m.Right / scale, screenBottom = m.Bottom / scale;
        double left = (screenLeft + screenRight - w) / 2, top = screenTop + 12;
        if (region is { } open)
        {
            double below = open.Bottom / scale + 12, above = open.Y / scale - h - 12;
            left = (open.X + open.Width / 2) / scale - w / 2;
            top = below + h <= screenBottom ? below : above >= screenTop ? above : screenBottom - h - 12;
        }
        left = Math.Max(screenLeft + 8, Math.Min(left, screenRight - w - 8));
        Canvas.SetLeft(this, Math.Round(left));
        Canvas.SetTop(this, Math.Round(top));
    }
}
