using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Markup;
using System.Windows.Media;
using DocShot.Core;
using DocShot.Desktop;

namespace DocShot.Ui;

/// <summary>Every setting, with every shortcut. Changes are saved as they are made.</summary>
internal sealed class SettingsWindow : Window
{
    /// <summary>One shortcut: its name, the button that changes it, and anything wrong with it underneath.</summary>
    private sealed class Row : StackPanel
    {
        public readonly Btn Key, Reset, Clear;
        public readonly TextBlock Shown = Make.Text(""), Message = Make.Text("");
        public readonly StackPanel Answers = Make.Row(8);

        public Row(string name, Action change, Action reset, Action clear)
        {
            Key = new($"Change the shortcut for {name}", Shown, _ => change()) { MinWidth = 128, Height = 28, Padding = new(10, 0, 10, 0), Ink = "ink", Outlined = true, Reachable = true };
            Reset = new("Back to the usual one", new Icon(Ui.Icon.Undo, 14), _ => reset()) { Width = 28, Height = 28, Reachable = true };
            Clear = new("No shortcut", new Icon(Ui.Icon.Close, 14), _ => clear()) { Width = 28, Height = 28, Reachable = true };
            var tools = Make.Row(4, Reset, Key, Clear);
            DockPanel.SetDock(tools, Dock.Right);
            var label = Make.Text(name, 13, 18);
            label.HorizontalAlignment = HorizontalAlignment.Left;
            (Message.TextWrapping, Message.HorizontalAlignment, Message.Margin) = (TextWrapping.Wrap, HorizontalAlignment.Left, new(0, 2, 0, 0));
            Answers.Margin = new(0, 6, 0, 4);
            Children.Add(new DockPanel { Children = { tools, label } });
            Children.Add(Message);
            Children.Add(Answers);
            Margin = new(0, 3, 0, 3);
        }
    }

    private readonly Settings settings;
    private readonly Shortcuts shortcuts;
    private readonly StartUp startUp;
    private Check startsWithWindows = null!;
    private readonly Dictionary<Command, Row> rows = [];
    private readonly StackPanel general = new();
    private Command? recording;
    /// <summary>A shortcut that was pressed but can't just be used, and why.</summary>
    private (Command Command, Chord Chord, KeyProblem Problem)? pending;

    public SettingsWindow(Settings settings, Shortcuts shortcuts, StartUp startUp)
    {
        (this.settings, this.shortcuts, this.startUp) = (settings, shortcuts, startUp);
        Title = "DocShot settings";
        (Width, Height, MinWidth, MinHeight) = (560, 720, 460, 320);
        WindowStartupLocation = WindowStartupLocation.CenterScreen;
        FontFamily = new(TextPainter.FontFamily);
        FontSize = 12;
        UseLayoutRounding = true;
        this.Paint(BackgroundProperty, "surface").Paint(ForegroundProperty, "ink");
        Resources.MergedDictionaries.Add((ResourceDictionary)XamlReader.Parse(Look));

        var page = new StackPanel { Margin = new(24, 20, 20, 24) };
        page.Children.Add(Heading("General", null));
        startsWithWindows = new("Start with Windows", startUp.IsOn, StartWithWindows, reachable: true) { Margin = new(0, 0, 0, 8) };
        general.Children.Add(startsWithWindows);
        general.Children.Add(new SettingsPanel(settings, reachable: true));
        page.Children.Add(general);
        page.Children.Add(Heading("Take a screenshot", "These work in any app."));
        Add(page, Scope.Anywhere);
        page.Children.Add(Heading("On the capture screen", "Esc goes back a step and the arrow keys nudge, whatever you choose here."));
        Add(page, Scope.Capture);
        page.Children.Add(Heading("After a screenshot",
            "These work while the pointer is on the card. You can use a key by itself, such as C. As other apps need those for typing, they only work for a few seconds after you move the pointer over the card. The keys on the card are lit while they work."));
        Add(page, Scope.Card);
        page.Children.Add(new Btn("Every shortcut back to the usual one", Make.Text("Reset every shortcut"), _ => ResetAll())
        {
            Height = 30, Padding = new(12, 0, 12, 0), Margin = new(0, 20, 0, 0), HorizontalAlignment = HorizontalAlignment.Left, Ink = "ink", Outlined = true, Reachable = true,
        });
        Content = new ScrollViewer { Content = page, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };

        PreviewKeyDown += (_, e) => { if (recording is not null) { e.Handled = true; Heard(e); } };
        // Windows only says when Print Screen is let go.
        PreviewKeyUp += (_, e) => { if (recording is not null && KeyNames.KeyOf(e) == Key.Snapshot) { e.Handled = true; Heard(e); } };
        Deactivated += (_, _) => Stop();
        // It may have been changed in Task Manager meanwhile.
        Activated += (_, _) => startsWithWindows.On = startUp.IsOn;
        settings.Changed += Show;
        shortcuts.Changed += Show;
        Closed += (_, _) => { Stop(); settings.Changed -= Show; shortcuts.Changed -= Show; };
        Show();
    }

    protected override unsafe void OnSourceInitialized(EventArgs e)
    {
        base.OnSourceInitialized(e);
        var dark = Theme.IsDark ? 1 : 0;
        Native.DwmSetWindowAttribute(new WindowInteropHelper(this).Handle, 20, &dark, 4);
    }

    private static StackPanel Heading(string text, string? note)
    {
        var title = Make.Text(text, 15, 20);
        (title.FontWeight, title.HorizontalAlignment) = (FontWeights.SemiBold, HorizontalAlignment.Left);
        var block = new StackPanel { Margin = new(0, 20, 0, 8), Children = { title } };
        if (note is not null)
        {
            var more = Make.Text(note, 12, 17).Paint(TextBlock.ForegroundProperty, "ink-muted");
            (more.TextWrapping, more.HorizontalAlignment, more.Margin) = (TextWrapping.Wrap, HorizontalAlignment.Left, new(0, 2, 0, 0));
            block.Children.Add(more);
        }
        return block;
    }

    private void Add(StackPanel page, Scope scope)
    {
        foreach (var e in Keymap.In(scope))
        {
            var c = e.Command;
            page.Children.Add(rows[c] = new(e.Name, () => Record(c), () => Ask(c, Keymap.Default[c]!.Value), () => Set(c, null)));
        }
    }

    private void StartWithWindows(bool on)
    {
        try { startUp.IsOn = on; }
        catch (Exception e) when (e is UnauthorizedAccessException or System.IO.IOException or System.Security.SecurityException)
        {
            MessageBox.Show(this, "Windows didn’t let DocShot change this: " + e.Message, "DocShot");
        }
        startsWithWindows.On = startUp.IsOn;
    }

    // Changing one

    private void Record(Command c)
    {
        var again = recording == c;
        Stop();
        if (again) return;
        (recording, pending) = (c, null);
        shortcuts.Paused = true;
        Show();
    }

    private void Stop()
    {
        if (recording is null) return;
        recording = null;
        shortcuts.Paused = false;
        Show();
    }

    private void Heard(KeyEventArgs e)
    {
        if (recording is not { } c || e.IsRepeat) return;
        var held = Keyboard.Modifiers;
        if (KeyNames.IsHeldKey(KeyNames.KeyOf(e)) && !held.HasFlag(ModifierKeys.Windows)) return;
        Press(Chord.Of(KeyNames.Of(e), new(held.HasFlag(ModifierKeys.Shift), held.HasFlag(ModifierKeys.Control), held.HasFlag(ModifierKeys.Alt))), held.HasFlag(ModifierKeys.Windows));
    }

    internal void Press(Chord chord, bool withWindowsKey = false)
    {
        if (recording is not { } c) return;
        Stop();
        // Esc backs out, except where it is the usual shortcut.
        if (chord == Chord.Of("Escape") && c != Command.CardClose) return;
        if (withWindowsKey) { pending = (c, chord, new("Windows keeps shortcuts with the Windows key for itself.", true)); Show(); }
        else Ask(c, chord);
    }

    /// <summary>Uses a shortcut if nothing stands in the way, and otherwise says what does.</summary>
    private void Ask(Command c, Chord chord)
    {
        if (settings.Keys.Check(c, chord) is { } problem) { pending = (c, chord, problem); Show(); }
        else Set(c, chord);
    }

    private void Set(Command c, Chord? chord)
    {
        pending = null;
        settings.Keys = settings.Keys.With(c, chord);
        settings.Save();
    }

    private void ResetAll()
    {
        if (MessageBox.Show(this, "Put every shortcut back to the usual one?", "DocShot", MessageBoxButton.OKCancel) != MessageBoxResult.OK) return;
        pending = null;
        settings.Keys = Keymap.Default;
        settings.Save();
    }

    // Showing them

    private new void Show()
    {
        foreach (var (c, row) in rows)
        {
            var chord = settings.Keys[c];
            row.Shown.Text = recording == c ? "Press the keys…" : chord?.ToString() ?? "None";
            row.Key.On = recording == c;
            row.Reset.Visibility = settings.Keys.IsDefault(c) ? Visibility.Hidden : Visibility.Visible;
            row.Clear.Visibility = chord is null ? Visibility.Hidden : Visibility.Visible;
            row.Answers.Children.Clear();
            var message = "";
            if (pending is { } p && p.Command == c)
            {
                message = p.Problem.Message;
                if (!p.Problem.Blocked)
                    row.Answers.With(Answer(p.Problem.Other is null ? "Use it anyway" : "Use it here instead", () => Set(c, p.Chord)), 8).With(Answer("Leave it as it was", () => { pending = null; Show(); }), 8);
            }
            else if (recording is null && chord is { } k && (shortcuts.IsTaken(c) || (Keymap.About(c).Scope == Scope.Card && !shortcuts.IsFree(k))))
                message = $"Another app is using {k}, so it won’t work here until that app lets go of it.";
            row.Message.Text = message;
            row.Message.Paint(TextBlock.ForegroundProperty, "danger");
            row.Message.Visibility = message == "" ? Visibility.Collapsed : Visibility.Visible;
            row.Answers.Visibility = row.Answers.Children.Count == 0 ? Visibility.Collapsed : Visibility.Visible;
        }
    }

    private static Btn Answer(string text, Action press) => new(text, Make.Text(text), _ => press()) { Height = 28, Padding = new(10, 0, 10, 0), Ink = "ink", Outlined = true, Reachable = true };

    internal Check StartsWithWindows => startsWithWindows;

    /// <summary>For tests, which press the buttons.</summary>
    internal (Btn Key, string Shown, string Message, IReadOnlyList<Btn> Answers) this[Command c] =>
        (rows[c].Key, rows[c].Shown.Text, rows[c].Message.Text, [.. rows[c].Answers.Children.OfType<Btn>()]);

    /// <summary>A thin scroll bar in DocShot's own colours.</summary>
    private const string Look = """
        <ResourceDictionary xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml">
          <Style TargetType="ScrollBar">
            <Setter Property="Width" Value="12"/><Setter Property="MinWidth" Value="12"/><Setter Property="Background" Value="Transparent"/>
            <Setter Property="Template"><Setter.Value>
              <ControlTemplate TargetType="ScrollBar">
                <Border Background="{TemplateBinding Background}"><Track x:Name="PART_Track" IsDirectionReversed="True">
                  <Track.DecreaseRepeatButton><RepeatButton Command="ScrollBar.PageUpCommand" Opacity="0" Focusable="False"/></Track.DecreaseRepeatButton>
                  <Track.IncreaseRepeatButton><RepeatButton Command="ScrollBar.PageDownCommand" Opacity="0" Focusable="False"/></Track.IncreaseRepeatButton>
                  <Track.Thumb><Thumb><Thumb.Template><ControlTemplate TargetType="Thumb">
                    <Border Background="Transparent"><Border Background="{DynamicResource control-edge}" CornerRadius="3" Width="6" Margin="0,2"/></Border>
                  </ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
                </Track></Border>
              </ControlTemplate>
            </Setter.Value></Setter>
          </Style>
        </ResourceDictionary>
        """;
}
