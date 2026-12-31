using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using DocShot.Core;

namespace DocShot.Ui;

/// <summary>Any colour: shade square, hue, hex code, the usual colours, or one from the screen.</summary>
internal sealed class ColourPicker : StackPanel
{
    public static readonly (string Name, string Hex)[] Usual =
    [
        ("Red", "#e63333"), ("Orange", "#f2801a"), ("Yellow", "#f2cc1a"), ("Green", "#33cc4d"), ("Blue", "#3380e6"), ("White", "#ffffff"), ("Black", "#000000"),
    ];

    public sealed record Options
    {
        public string? Value { get; init; }
        public bool AllowNone { get; init; }
        public string PickTitle { get; init; } = "Pick from the screen";
        public required Action<string?, string?> Change { get; init; }
        /// <summary>Hands over to the eyedropper, where there is one.</summary>
        public Action? Pick { get; init; }
        public (double Value, Action<double, string> Change)? Opacity { get; init; }
    }

    /// <summary>White to the full colour across, and down to black.</summary>
    private sealed class Shades : FrameworkElement
    {
        public Hsv At;
        public event Action<double, double, bool>? Take;
        public Shades() => (Height, Cursor) = (130, Cursors.Cross);

        protected override void OnRender(DrawingContext g)
        {
            var r = new Rect(RenderSize);
            var full = Theme.Solid(Colour.HsvToHex(new(At.H, 1, 1))).Color;
            g.DrawRoundedRectangle(new LinearGradientBrush(Colors.White, full, 0), null, r, Theme.RadiusXs, Theme.RadiusXs);
            g.DrawRoundedRectangle(new LinearGradientBrush(Color.FromArgb(0, 0, 0, 0), Colors.Black, 90), null, r, Theme.RadiusXs, Theme.RadiusXs);
            var p = new Point(At.S * r.Width, (1 - At.V) * r.Height);
            g.DrawEllipse(null, new Pen(Theme.Solid(0x00000088), 1), p, 6.5, 6.5);
            g.DrawEllipse(null, new Pen(Brushes.White, 2), p, 5, 5);
        }

        private void Send(MouseEventArgs e, bool first)
        {
            var p = e.GetPosition(this);
            Take?.Invoke(Math.Clamp(p.X / ActualWidth, 0, 1), 1 - Math.Clamp(p.Y / ActualHeight, 0, 1), first);
        }
        protected override void OnMouseLeftButtonDown(MouseButtonEventArgs e) { e.Handled = true; CaptureMouse(); Send(e, true); }
        protected override void OnMouseMove(MouseEventArgs e) { if (IsMouseCaptured) Send(e, false); }
        protected override void OnMouseLeftButtonUp(MouseButtonEventArgs e) { e.Handled = true; ReleaseMouseCapture(); }
    }

    private static int gestures;
    private readonly Shades shades = new();
    private readonly Slider hue;
    private readonly TextBox hex;
    private Hsv hsv;
    private string group = "";
    private bool showing;

    public ColourPicker(Options o)
    {
        Width = 216;
        hsv = Colour.HexToHsv(o.Value ?? "#e63333");
        void Send() { Display(); o.Change(Colour.HsvToHex(hsv), group); }
        shades.Take += (s, v, first) =>
        {
            if (first) group = $"colour-{++gestures}";
            hsv = new(hsv.H, s, v);
            Send();
        };
        hue = new("Hue", 0, 359, 1, (v, g) => { group = g; hsv = hsv with { H = v }; Send(); }, hue: true) { Width = 216 };

        hex = new TextBox
        {
            MaxLength = 7, FontFamily = new("Consolas"), BorderThickness = new(0), Background = Brushes.Transparent, VerticalAlignment = VerticalAlignment.Center, Padding = new(6, 0, 6, 0),
            FocusVisualStyle = null,
        }.Paint(Control.ForegroundProperty, "ink").Paint(System.Windows.Controls.Primitives.TextBoxBase.CaretBrushProperty, "ink");
        AutomationProperties.SetName(hex, "Hex code");
        void Typed()
        {
            if (Colour.ParseHex(hex.Text) is not { } c || c == Colour.HsvToHex(hsv)) return;
            hsv = Colour.HexToHsv(c);
            o.Change(c, null);
        }
        hex.TextChanged += (_, _) => { if (!showing && hex.Text.Replace("#", "").Length == 6) { Typed(); Display(); } };
        hex.KeyDown += (_, e) => { if (e.Key == Key.Enter) { e.Handled = true; Typed(); Window.GetWindow(this)!.Focus(); } };
        hex.LostKeyboardFocus += (_, _) => Display();
        var field = new Border { Height = 28, BorderThickness = new(1), CornerRadius = new(Theme.RadiusXs), Child = hex, Margin = new(0, 0, 8, 0) }
            .Paint(Border.BackgroundProperty, "control-surface").Paint(Border.BorderBrushProperty, "control-edge");
        hex.IsKeyboardFocusedChanged += (_, _) => field.Paint(Border.BorderBrushProperty, hex.IsKeyboardFocused ? "ember" : "control-edge");
        var row = new DockPanel();
        if (o.Pick is { } fromScreen)
        {
            var pick = new Btn(o.PickTitle, new Icon(Icon.Dropper), _ => fromScreen()) { Width = 34, Height = 28 };
            DockPanel.SetDock(pick, Dock.Right);
            row.Children.Add(pick);
        }
        else field.Margin = new(0);
        row.Children.Add(field);

        var swatches = new Grid { Height = 28 };
        void Add(Btn b)
        {
            swatches.ColumnDefinitions.Add(new());
            Grid.SetColumn(b, swatches.Children.Count);
            swatches.Children.Add(b);
        }
        if (o.AllowNone) Add(new("None", new Swatch(16, 16, 8, null), _ => o.Change(null, null)) { Width = 24 });
        foreach (var (name, value) in Usual)
            Add(new(name, new Swatch(16, 16, 8, value), _ => { hsv = Colour.HexToHsv(value); Display(); o.Change(value, null); }) { Width = 24 });
        // The first and last sit at the ends, as the space goes between them.
        for (var i = 0; i < swatches.Children.Count; i++)
        {
            Grid.SetColumnSpan(swatches.Children[i], swatches.Children.Count);
            Grid.SetColumn(swatches.Children[i], 0);
            var b = (Btn)swatches.Children[i];
            b.HorizontalAlignment = HorizontalAlignment.Left;
            b.Margin = new((216.0 - 24) / (swatches.Children.Count - 1) * i, 0, 0, 0);
        }

        this.With(shades, 8).With(hue, 8).With(row, 8).With(swatches, 8);
        if (o.Opacity is { } opacity)
        {
            var s = new LabelledSlider("Opacity", (10, 100), 5, v => $"{v}%", (v, g) => opacity.Change(v / 100, g), fill: true);
            s.Show(Math.Round(opacity.Value * 100));
            this.With(s, 8);
        }
        Display();
    }

    private void Display()
    {
        shades.At = hsv;
        shades.InvalidateVisual();
        hue.Value = Math.Round(hsv.H);
        if (hex.IsKeyboardFocused) return;
        showing = true;
        hex.Text = Colour.HsvToHex(hsv).ToUpperInvariant();
        showing = false;
    }
}

/// <summary>The settings, for the panel that opens from the toolbar and from a card.</summary>
internal sealed class SettingsPanel : StackPanel
{
    /// <summary>With <c>openAll</c> there is a way to the window with every setting.</summary>
    public SettingsPanel(Settings settings, Action? openAll = null, bool reachable = false)
    {
        var seconds = new LabelledSlider("Card stays for", (Settings.MinCardSeconds, Settings.MaxCardSeconds), 1, v => $"{v} s", (v, _) => { settings.CardSeconds = v; settings.Save(); }, fill: true, reachable);
        seconds.Show(settings.CardSeconds);
        void Show() => seconds.Visibility = settings.CardStays ? Visibility.Collapsed : Visibility.Visible;
        Show();
        this.With(new Check("Copy to the clipboard automatically", settings.CopyAutomatically, on => { settings.CopyAutomatically = on; settings.Save(); }, reachable), 8)
            .With(new Check("Keep the region open after selecting it", settings.KeepRegion, on => { settings.KeepRegion = on; settings.Save(); }, reachable), 8)
            .With(new Check("Give the card the keyboard after a screenshot", settings.CardTakesKeyboard, on => { settings.CardTakesKeyboard = on; settings.Save(); }, reachable), 8)
            .With(new Check("Keep the card until I close it", settings.CardStays, on => { settings.CardStays = on; Show(); settings.Save(); }, reachable), 8)
            .With(seconds, 8);
        if (openAll is not null)
            this.With(new Btn("Every setting, with shortcuts", Make.Text("All settings and shortcuts…"), _ => openAll()) { Height = 26, Padding = new(8, 0, 8, 0), Margin = new(-8, 0, 0, -4), HorizontalAlignment = HorizontalAlignment.Left }, 8);
    }
}
