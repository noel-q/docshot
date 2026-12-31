using System.IO;
using Microsoft.Win32;

namespace DocShot.Desktop;

/// <summary>
/// Whether Windows starts DocShot when someone signs in. Windows' own list is the only record, so this always agrees with
/// Task Manager, where it can be switched off too.
/// </summary>
internal sealed class StartUp(string root = @"Software\Microsoft\Windows\CurrentVersion", string? program = null)
{
    private const string Name = "DocShotCs";
    private readonly string run = root + @"\Run", approved = root + @"\Explorer\StartupApproved\Run";
    private readonly string program = program ?? Environment.ProcessPath!;

    private string? Entry
    {
        get
        {
            using var key = Registry.CurrentUser.OpenSubKey(run);
            return key?.GetValue(Name) as string;
        }
    }

    public bool IsOn
    {
        get
        {
            if (Entry is null) return false;
            // Task Manager leaves the entry and notes here that it is off, with an odd first number.
            using var key = Registry.CurrentUser.OpenSubKey(approved);
            return key?.GetValue(Name) is not byte[] { Length: > 0 } state || state[0] % 2 == 0;
        }
        set
        {
            using (var key = Registry.CurrentUser.CreateSubKey(run))
                if (value) key.SetValue(Name, $"\"{program}\""); else key.DeleteValue(Name, false);
            using var note = Registry.CurrentUser.OpenSubKey(approved, true);
            note?.DeleteValue(Name, false);
        }
    }

    /// <summary>Points Windows at this copy if the one it would start has gone, such as after installing to another folder.</summary>
    public void Repair()
    {
        if (Entry is not { } entry || File.Exists(entry.Trim('"'))) return;
        using var key = Registry.CurrentUser.CreateSubKey(run);
        key.SetValue(Name, $"\"{program}\"");
    }
}
