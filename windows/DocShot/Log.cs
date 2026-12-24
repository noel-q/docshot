using System.Diagnostics;

namespace DocShot;

/// <summary>Timings, written only when <c>DOCSHOT_LOG</c> is set.</summary>
internal static class Log
{
    private static readonly bool On = Environment.GetEnvironmentVariable("DOCSHOT_LOG") is not null;
    private static readonly Stopwatch Since = new();

    public static void Restart() => Since.Restart();
    public static void Write(string what) { if (On) { Console.Error.WriteLine($"{Since.ElapsedMilliseconds} ms {what}"); Console.Error.Flush(); } }
}
