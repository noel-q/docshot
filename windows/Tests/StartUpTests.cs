using DocShot.Desktop;
using Microsoft.Win32;
using Xunit;

namespace DocShot.Tests;

/// <summary>Uses a list of its own, never the one Windows starts things from.</summary>
public sealed class StartUpTests : IDisposable
{
    private const string Root = @"Software\DocShotTests";
    private const string Here = @"C:\Windows\explorer.exe", Gone = @"C:\Nowhere\DocShotCs.exe";
    private static string? Entry => Registry.GetValue(@"HKEY_CURRENT_USER\" + Root + @"\Run", "DocShotCs", null) as string;
    private static void Note(byte first) =>
        Registry.SetValue(@"HKEY_CURRENT_USER\" + Root + @"\Explorer\StartupApproved\Run", "DocShotCs", new byte[] { first, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }, RegistryValueKind.Binary);

    public StartUpTests() => Dispose();
    public void Dispose() => Registry.CurrentUser.DeleteSubKeyTree(Root, false);

    [Fact] public void Is_off_until_asked_for_and_goes_away_again()
    {
        var s = new StartUp(Root, Here);
        Assert.False(s.IsOn);
        s.IsOn = true; Assert.True(s.IsOn); Assert.Equal($"\"{Here}\"", Entry);
        s.IsOn = false; Assert.False(s.IsOn); Assert.Null(Entry);
    }

    [Fact] public void Follows_Task_Manager_and_can_be_switched_back_on()
    {
        var s = new StartUp(Root, Here) { IsOn = true };
        Note(2); Assert.True(s.IsOn);
        Note(3); Assert.False(s.IsOn);
        s.IsOn = true; Assert.True(s.IsOn);
    }

    [Fact] public void Only_a_missing_program_is_replaced()
    {
        var s = new StartUp(Root, Here);
        s.Repair(); Assert.Null(Entry);
        new StartUp(Root, Gone).IsOn = true; s.Repair(); Assert.Equal($"\"{Here}\"", Entry);
        new StartUp(Root, @"C:\Another\Copy.exe").Repair(); Assert.Equal($"\"{Here}\"", Entry);
    }
}
