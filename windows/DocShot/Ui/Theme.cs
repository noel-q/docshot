using System.Windows;
using System.Windows.Controls;
using System.Windows.Markup;
using System.Windows.Media;
using DocShot.Core;
using Microsoft.Win32;

namespace DocShot.Ui;

/// <summary>The Quiet design tokens DocShot for Windows uses, from the Mac app's QuietTokens.swift. The accent can be anyone's own.</summary>
internal static class Theme
{
    public const double RadiusXs = 6, RadiusSm = 10, RadiusMd = 14;

    private static readonly (string Name, uint Dark, uint Light)[] Tokens =
    [
        ("surface", 0x1a1918ff, 0xffffffff), ("surface-raised", 0x232220ff, 0xf2f1eeff), ("control-surface", 0x2a2927ff, 0xffffffff),
        ("hover", 0xffffff0a, 0x1a191708), ("selection", 0xffffff1a, 0x1a191714), ("rim", 0xffffffcc, 0x1a1917ff),
        ("line", 0xffffff14, 0x1a191714), ("line-strong", 0xffffff24, 0x1a191724), ("control-edge", 0x75716bff, 0x8f8a83ff),
        ("ink", 0xf4f2efff, 0x1a1917ff), ("ink-muted", 0xa8a49eff, 0x5f5b55ff), ("ink-faint", 0x8a867fff, 0x6e6a64ff),
        ("ember", 0xf59b42ff, 0xbd4509ff), ("ember-hover", 0xf6a95cff, 0xa33b08ff), ("on-accent", 0x141210ff, 0xffffffff),
        ("track", 0x3b3b3bff, 0xefefefff), ("track-edge", 0x858585ff, 0xb2b2b2ff), ("danger", 0xff6f61ff, 0xc42d1fff),
    ];

    public static SolidColorBrush Solid(uint rgba)
    {
        var brush = new SolidColorBrush(Color.FromArgb((byte)rgba, (byte)(rgba >> 24), (byte)(rgba >> 16), (byte)(rgba >> 8)));
        brush.Freeze();
        return brush;
    }

    public static SolidColorBrush Solid(string hex) => Solid(Convert.ToUInt32(hex[1..], 16) << 8 | 0xff);

    public static bool IsDark { get; private set; }
    /// <summary>What an accent starts as when none has been chosen.</summary>
    public static string UsualAccent => IsDark ? "#f59b42" : "#bd4509";

    /// <summary>Uses what the settings ask for from now on, and what Windows does when that is what they ask for.</summary>
    public static void Follow(Settings settings)
    {
        Application.Current.Resources.MergedDictionaries.Add((ResourceDictionary)XamlReader.Parse(ToolTips));
        // They would otherwise take a second, which is long when icons are all there is to go by.
        ToolTipService.InitialShowDelayProperty.OverrideMetadata(typeof(FrameworkElement), new FrameworkPropertyMetadata(350));
        Load(settings.Theme, settings.Accent);
        settings.Changed += () => Load(settings.Theme, settings.Accent);
        SystemEvents.UserPreferenceChanged += (_, e) =>
        {
            if (e.Category == UserPreferenceCategory.General) Application.Current.Dispatcher.BeginInvoke(() => Load(settings.Theme, settings.Accent));
        };
    }

    private static (bool Dark, string? Accent)? loaded;

    public static void Load(ThemeChoice choice, string? accent = null)
    {
        var dark = choice == ThemeChoice.System
            ? Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "AppsUseLightTheme", 1) is 0
            : choice == ThemeChoice.Dark;
        if (loaded == (dark, accent)) return;
        loaded = (dark, accent);
        IsDark = dark;
        var resources = Application.Current.Resources;
        foreach (var (name, inDark, inLight) in Tokens) resources[name] = Solid(IsDark ? inDark : inLight);
        if (accent is not null)
        {
            resources["ember"] = Solid(accent);
            resources["ember-hover"] = Solid(Colour.Mixed(accent, Colour.ReadableOn(accent) == "#ffffff" ? "#ffffff" : "#000000", 0.14));
            resources["on-accent"] = Solid(Colour.ReadableOn(accent));
        }
        // Some parts draw themselves, and only do it again when told to.
        foreach (Window w in Application.Current.Windows) Redraw(w);
        Changed?.Invoke();
    }

    public static event Action? Changed;

    private static void Redraw(DependencyObject at)
    {
        (at as UIElement)?.InvalidateVisual();
        for (var i = 0; i < VisualTreeHelper.GetChildrenCount(at); i++) Redraw(VisualTreeHelper.GetChild(at, i));
    }

    private const string ToolTips = """
        <ResourceDictionary xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation">
          <Style TargetType="ToolTip">
            <Setter Property="Foreground" Value="{DynamicResource ink}"/><Setter Property="FontFamily" Value="Segoe UI"/><Setter Property="FontSize" Value="12"/>
            <Setter Property="HasDropShadow" Value="False"/>
            <Setter Property="Template"><Setter.Value>
              <ControlTemplate TargetType="ToolTip">
                <Border Background="{DynamicResource surface-raised}" BorderBrush="{DynamicResource line-strong}" BorderThickness="1" CornerRadius="6" Padding="9,5,9,6" Margin="0,0,0,4">
                  <ContentPresenter/>
                </Border>
              </ControlTemplate>
            </Setter.Value></Setter>
          </Style>
        </ResourceDictionary>
        """;

    public static Brush Get(string token) => (Brush)Application.Current.Resources[token];

    /// <summary>Uses a token for a colour, and follows it when it changes.</summary>
    public static T Paint<T>(this T e, DependencyProperty property, string token) where T : FrameworkElement { e.SetResourceReference(property, token); return e; }
}
