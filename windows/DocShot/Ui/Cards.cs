using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using DocShot.Core;
using DocShot.Desktop;

namespace DocShot.Ui;

/// <summary>What shows in the corner after a capture. It leaves by itself only once the picture is safe somewhere.</summary>
internal sealed class PreviewCard : Grid
{
    public const double PictureWidth = 306, PictureHeight = 180;

    private static readonly (CardAction Action, string Name, string Title, Command Command, string Icon)[] Buttons =
    [
        (CardAction.Copy, "Copy", "Copy to the clipboard", Command.CardCopy, Icon.Copy), (CardAction.Edit, "Edit", "Change the drawings", Command.CardEdit, Icon.Edit),
        (CardAction.Pin, "Pin", "Keep on top of other windows", Command.CardPin, Icon.Pin), (CardAction.Save, "Save", "Save as a file", Command.CardSave, Icon.Save),
        (CardAction.Again, "Recapture", "Choose the region again and keep your drawings", Command.CardAgain, Icon.Again),
    ];

    private readonly Settings settings;
    private readonly Func<bool> held;
    private readonly Action<CardAction, FrameworkElement> press;
    private readonly TextBlock status = Make.Text("");
    private readonly DispatcherTimer timer = new();
    private readonly Border edge;
    private readonly List<Action<Keymap, CardKeys>> labels = [];
    private bool safe;

    /// <summary><c>held</c> keeps the card up, such as while its settings are open.</summary>
    public PreviewCard(BitmapSource image, double width, double height, Settings settings, Func<bool> held, Action<CardAction, FrameworkElement> press)
    {
        (this.settings, this.held, this.press) = (settings, held, press);
        Width = 332;
        var picture = new Border { Width = width, Height = height, CornerRadius = new(Theme.RadiusXs), Background = new ImageBrush(image) { Stretch = Stretch.Fill }, HorizontalAlignment = HorizontalAlignment.Center };
        var line = new Border { Margin = new(-1), BorderThickness = new(1), CornerRadius = new(Theme.RadiusXs + 1) }.Paint(Border.BorderBrushProperty, "line");
        picture.Child = line;

        status.HorizontalAlignment = HorizontalAlignment.Left;
        status.Paint(TextBlock.ForegroundProperty, "ink-muted");
        var close = new Btn("Close", new Icon(Icon.Close), b => press(CardAction.Close, b)) { Width = 24, Height = 24 };
        labels.Add((keys, _) => close.ToolTip = keys.Titled("Close", Command.CardClose));
        var tools = Make.Row(2,
            new Btn("Settings", new Icon(Icon.Settings), b => press(CardAction.Settings, b)) { Width = 24, Height = 24 },
            close);
        DockPanel.SetDock(tools, Dock.Right);

        var row = new Grid();
        foreach (var (action, name, title, command, icon) in Buttons)
        {
            if (row.Children.Count > 0) row.ColumnDefinitions.Add(new() { Width = new(2) });
            row.ColumnDefinitions.Add(new());
            var key = Make.KeyName("");
            var b = new Btn(title, Make.Column(3, new Icon(icon), Make.Text(name, 11, 14.3), key), at => press(action, at)) { Height = 56 };
            labels.Add((keys, held) =>
            {
                key.Text = keys.Label(command);
                b.ToolTip = keys.Titled(title, command);
                // Lit while pressing it would work, as a key without Ctrl only does for a moment.
                key.Paint(TextBlock.ForegroundProperty, keys[command] is { } k && (held == CardKeys.All || (held == CardKeys.NotTyped && !k.Types)) ? "ink" : "ink-faint");
            });
            SetColumn(b, row.ColumnDefinitions.Count - 1);
            row.Children.Add(b);
        }
        Children.Add(Make.Panel(Make.Column(8, picture, new DockPanel { Height = 24, Children = { tools, status } }, row), new(12), out edge));
        System.Windows.Automation.AutomationProperties.SetName(this, "Screenshot");
        MouseEnter += (_, _) => timer.Stop();
        MouseLeave += (_, _) => Wait();
        // Time spent behind a capture doesn't count: nobody could see the card then.
        timer.Tick += (_, _) =>
        {
            timer.Stop();
            if (IsVisible && !held() && !IsMouseOver && !Paused) press(CardAction.Close, this); else Wait();
        };
    }

    /// <summary>Shows the shortcuts, and which of them would work now.</summary>
    public void Relabel(CardKeys held) { foreach (var l in labels) l(settings.Keys, held); }

    /// <summary>Set while the capture screen covers the cards.</summary>
    public bool Paused { get; set; }

    /// <summary>The card that the keys act on.</summary>
    public bool Marked { set => edge.Paint(Border.BorderBrushProperty, value ? "ember" : "line-strong"); }

    /// <summary><c>isSafe</c> says the picture has been copied, saved or pinned, so the card may go.</summary>
    public void Say(string text, bool isSafe)
    {
        status.Text = text;
        safe |= isSafe;
        if (!IsMouseOver) Wait();
    }

    public void Hide() { timer.Stop(); Visibility = Visibility.Collapsed; }
    public void Show() { Visibility = Visibility.Visible; Wait(); }
    public void Stop() => timer.Stop();

    /// <summary>Starts the time again, for when the settings change too.</summary>
    public void Wait()
    {
        timer.Stop();
        if (!safe || Visibility != Visibility.Visible || settings.CardStays) return;
        timer.Interval = TimeSpan.FromSeconds(settings.CardSeconds);
        timer.Start();
    }
}

/// <summary>The window in the corner that holds the cards. It is only ever as big as they are.</summary>
internal sealed class CardsWindow : OwnWindow
{
    private const double Edge = 16;
    private readonly Canvas root = new();
    private readonly StackPanel stack = new() { HorizontalAlignment = HorizontalAlignment.Right };
    private readonly Dictionary<string, PreviewCard> cards = [];
    private readonly Popover popover;
    private readonly Settings settings;
    private Core.Box corner;
    private bool over, capturing;
    private CardKeys held;
    private Core.Pt lastPointer;
    private readonly DispatcherTimer still = new() { Interval = TimeSpan.FromSeconds(4) };

    public event Action<string, CardAction>? Act;
    public event Action? OpenSettings;
    /// <summary>The card's keys work only while the pointer is on it, so the app in use keeps its own.</summary>
    public event Action<CardKeys>? Hovered;

    public CardsWindow(Settings settings) : base(takesKeyboard: false, seeThrough: true)
    {
        this.settings = settings;
        Canvas.SetRight(stack, Edge);
        Canvas.SetBottom(stack, Edge);
        root.Children.Add(stack);
        Content = root;
        popover = new(root);
        stack.MouseEnter += (_, _) => Hover(true);
        stack.MouseLeave += (_, _) => Hover(false);
        // A key without Ctrl or Alt is one people type with, and the app in use still has the keyboard. So it is only taken for
        // a few seconds after the pointer moves over a card, and never because a card appeared under a pointer at rest.
        stack.MouseMove += (_, _) =>
        {
            var p = Desktop.Screen.Cursor;
            if (!over || p == lastPointer) return;
            lastPointer = p;
            still.Stop();
            still.Start();
            Hold(CardKeys.All);
        };
        still.Tick += (_, _) => { still.Stop(); if (over) Hold(CardKeys.NotTyped); };
        settings.Changed += Restart;
        DpiChanged += (_, _) => Dispatcher.BeginInvoke(Fit);
    }

    private void Hover(bool now)
    {
        if (now != over)
        {
            over = now;
            still.Stop();
            lastPointer = Desktop.Screen.Cursor;
            Hold(now ? CardKeys.NotTyped : CardKeys.None);
        }
        Mark();
    }

    private void Hold(CardKeys keys)
    {
        if (keys == held) return;
        held = keys;
        Hovered?.Invoke(keys);
        foreach (var c in cards.Values) c.Relabel(keys);
    }

    private void Mark()
    {
        var target = Target();
        foreach (var card in cards.Values) card.Marked = card == target.Value;
    }

    public void Add(string id, BitmapSource image, double width, double height, Core.Box workArea)
    {
        corner = workArea;
        var card = new PreviewCard(image, width, height, settings, () => popover.Open, (action, from) => Press(id, action, from)) { Paused = capturing };
        card.MouseEnter += (_, _) => Mark();
        cards[id] = card;
        card.Relabel(held);
        stack.With(card, 8);
        Fit();
    }

    public void Say(string id, string text, bool safe) => cards.GetValueOrDefault(id)?.Say(text, safe);
    public void Hide(string id) { popover.Close(); cards.GetValueOrDefault(id)?.Hide(); Fit(); }
    public void Show(string id) { cards.GetValueOrDefault(id)?.Show(); Fit(); }

    public void Remove(string id)
    {
        popover.Close();
        if (cards.Remove(id, out var card)) { card.Stop(); stack.Children.Remove(card); }
        if (stack.Children.Count > 0) ((FrameworkElement)stack.Children[0]).Margin = new(0);
        Fit();
    }

    private KeyValuePair<string, PreviewCard> Target()
    {
        var all = stack.Children.OfType<PreviewCard>().Where(c => c.Visibility == Visibility.Visible).Select(c => cards.First(p => p.Value == c)).ToList();
        return all.FirstOrDefault(p => p.Value.IsMouseOver) is { Value: not null } under ? under : all.LastOrDefault();
    }

    /// <summary>Acts on the card under the pointer, or on the newest.</summary>
    public void Key(CardAction action)
    {
        if (action == CardAction.Close && popover.Open) { popover.Close(); return; }
        if (Target() is { Value: { } card } target) Press(target.Key, action, card);
    }

    private void Press(string id, CardAction action, FrameworkElement from)
    {
        if (action == CardAction.Settings) popover.Toggle(from, () => new SettingsPanel(settings, () => { popover.Close(); OpenSettings?.Invoke(); }));
        else Act?.Invoke(id, action);
    }

    /// <summary>Gives every card its full time again.</summary>
    private void Restart() { foreach (var c in cards.Values) { c.Wait(); c.Relabel(held); } }

    public bool Capturing
    {
        set
        {
            capturing = value;
            foreach (var c in cards.Values) c.Paused = value;
            // The capture screen needs Esc and Ctrl+C for itself.
            if (value) { popover.Close(); Hover(false); Vanish(); }
            // A card that was under the pointer when the capture opened never heard it leave.
            else { Restart(); Fit(); }
        }
    }

    private void Fit()
    {
        stack.Measure(new(double.PositiveInfinity, double.PositiveInfinity));
        var s = stack.DesiredSize;
        // A window that goes from under the pointer never says the pointer left.
        if (s.Height == 0) { Hover(false); Vanish(); return; }
        if (capturing) return;
        double width = Math.Ceiling((s.Width + Edge * 2) * Scale), height = Math.Min(Math.Ceiling((s.Height + Edge * 2) * Scale), corner.Height);
        Place(new(corner.Right - width, corner.Bottom - height, width, height));
        Mark();
    }
}
