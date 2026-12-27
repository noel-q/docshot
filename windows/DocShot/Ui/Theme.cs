using System.Windows;
using System.Windows.Media;
using Microsoft.Win32;

namespace DocShot.Ui;

/// <summary>The Quiet design tokens DocShot for Windows uses, from the Mac app's QuietTokens.swift. They follow Windows' light or dark setting.</summary>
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

    public static void Follow()
    {
        Load();
        SystemEvents.UserPreferenceChanged += (_, e) => { if (e.Category == UserPreferenceCategory.General) Application.Current.Dispatcher.BeginInvoke(() => Load()); };
    }

    public static bool IsDark { get; private set; }

    public static void Load(bool? dark = null)
    {
        IsDark = dark ?? Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "AppsUseLightTheme", 1) is 0;
        foreach (var (name, inDark, inLight) in Tokens) Application.Current.Resources[name] = Solid(IsDark ? inDark : inLight);
    }

    public static Brush Get(string token) => (Brush)Application.Current.Resources[token];

    /// <summary>Uses a token for a colour, and follows it when it changes.</summary>
    public static T Paint<T>(this T e, DependencyProperty property, string token) where T : FrameworkElement { e.SetResourceReference(property, token); return e; }
}
