using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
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

    private static readonly (CardAction Action, string Name, Command Command, string Icon)[] Buttons =
    [
        (CardAction.Copy, "Copy to the clipboard", Command.CardCopy, Icon.Copy), (CardAction.Edit, "Change the drawings", Command.CardEdit, Icon.Edit),
        (CardAction.Pin, "Keep on top of other windows", Command.CardPin, Icon.Pin), (CardAction.Save, "Save as a file", Command.CardSave, Icon.Save),
        (CardAction.Again, "Choose the region again and keep your drawings", Command.CardAgain, Icon.Again),
    ];

    private readonly Settings settings;
    private readonly Func<bool> held;
    private readonly Action<CardAction, FrameworkElement> press;
    private readonly TextBlock status = Make.Text("");
    private readonly DispatcherTimer timer = new();
    private readonly Border edge;
    private readonly List<Action<Keymap>> labels = [];
    private bool safe;

    /// <summary><c>held</c> keeps the card up, such as while its settings are open.</summary>
    public PreviewCard(BitmapSource image, double width, double height, Settings settings, Func<bool> held, Action<CardAction, FrameworkElement> press)
    {
        (this.settings, this.held, this.press) = (settings, held, press);
        Width = 332;
        var picture = new Border { Width = width, Height = height, CornerRadius = new(Theme.RadiusXs), Background = new ImageBrush(image) { Stretch = Stretch.Fill }, HorizontalAlignment = HorizontalAlignment.Center };
        var line = new Border { Margin = new(-1), BorderThickness = new(1), CornerRadius = new(Theme.RadiusXs + 1) }.Paint(Border.BorderBrushProperty, "line");
        picture.Child = line;

        (status.HorizontalAlignment, status.TextWrapping, status.Visibility) = (HorizontalAlignment.Left, TextWrapping.Wrap, Visibility.Collapsed);
        status.Paint(TextBlock.ForegroundProperty, "ink-muted");
        var close = new Btn("Close", new Icon(Icon.Close), b => press(CardAction.Close, b)) { Width = 24, Height = 24 };
        labels.Add(keys => close.ToolTip = keys.Titled("Close", Command.CardClose));
        var tools = Make.Row(2, new Btn("Settings", new Icon(Icon.Settings), b => press(CardAction.Settings, b)) { Width = 24, Height = 24 }, close);
        tools.VerticalAlignment = VerticalAlignment.Center;
        DockPanel.SetDock(tools, Dock.Right);

        var row = Make.Row(8);
        foreach (var (action, name, command, icon) in Buttons)
        {
            var b = new Btn(name, new Icon(icon), at => press(action, at)) { Width = 36, Height = 36, Tile = true };
            ToolTipService.SetPlacement(b, PlacementMode.Top);
            labels.Add(keys => b.ToolTip = keys.Titled(name, command));
            row.With(b, 8);
        }
        Children.Add(Make.Panel(Make.Column(10, picture, status, new DockPanel { Children = { tools, row } }), new(12), out edge));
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

    /// <summary>Names the shortcuts in the tooltips, as they are set now.</summary>
    public void Relabel() { foreach (var l in labels) l(settings.Keys); }

    /// <summary>Set while the capture screen covers the cards.</summary>
    public bool Paused { get; set; }

    /// <summary>The card that the keys act on.</summary>
    public bool Marked { set => edge.Paint(Border.BorderBrushProperty, value ? "ember" : "line-strong"); }

    /// <summary>
    /// Only news that someone couldn't guess, such as a copy that failed. <c>isSafe</c> says the picture has been copied, saved or pinned, so the card may go.
    /// </summary>
    public void Say(string text, bool isSafe)
    {
        status.Text = text;
        status.Visibility = text == "" ? Visibility.Collapsed : Visibility.Visible;
        // Everything round it can otherwise keep the size it had while this was hidden.
        for (DependencyObject at = status; at is UIElement e && at != Parent; at = VisualTreeHelper.GetParent(at)) e.InvalidateMeasure();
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
        // Only when it was given the keyboard. Otherwise its keys arrive one by one, through Windows.
        Focusable = true;
        FocusVisualStyle = null;
        PreviewKeyDown += (_, e) =>
        {
            var held = Keyboard.Modifiers;
            var chord = Chord.Of(KeyNames.Of(e), new(held.HasFlag(ModifierKeys.Shift), held.HasFlag(ModifierKeys.Control), held.HasFlag(ModifierKeys.Alt)));
            if (settings.Keys.Find(Scope.Card, chord) is not { } command) return;
            e.Handled = true;
            if (!e.IsRepeat) Key(ActionOf(command));
        };
        settings.Changed += Restart;
        DpiChanged += (_, _) => Dispatcher.BeginInvoke(Fit);
    }

    /// <summary><c>CardCopy</c> is <c>Copy</c>, and so on.</summary>
    public static CardAction ActionOf(Command command) => Enum.Parse<CardAction>(command.ToString()["Card".Length..]);

    public bool HasKeyboard => Native.GetForegroundWindow() == Hwnd;
    /// <summary>The cards are going while they have the keyboard, so it should go back to where it was.</summary>
    public event Action? KeyboardFreed;

    /// <summary>Has the keyboard until someone goes elsewhere or the last card is gone.</summary>
    public void TakeKeyboard()
    {
        if (cards.Count == 0) return;
        Native.SetForegroundWindow(Hwnd);
        Keyboard.Focus(this);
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
        card.Relabel();
        stack.With(card, 8);
        Fit();
    }

    public void Say(string id, string text, bool safe) { cards.GetValueOrDefault(id)?.Say(text, safe); Fit(); }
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
    private void Restart() { foreach (var c in cards.Values) { c.Wait(); c.Relabel(); } }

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
        stack.InvalidateMeasure();
        stack.Measure(new(double.PositiveInfinity, double.PositiveInfinity));
        var s = stack.DesiredSize;
        // A window that goes from under the pointer never says the pointer left.
        if (s.Height == 0)
        {
            Hover(false);
            if (HasKeyboard) KeyboardFreed?.Invoke();
            Vanish();
            return;
        }
        if (capturing) return;
        double width = Math.Ceiling((s.Width + Edge * 2) * Scale), height = Math.Min(Math.Ceiling((s.Height + Edge * 2) * Scale), corner.Height);
        Place(new(corner.Right - width, corner.Bottom - height, width, height));
        Mark();
    }
}
