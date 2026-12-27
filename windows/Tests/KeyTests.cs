using System.Text.Json.Nodes;
using DocShot.Core;
using Xunit;

namespace DocShot.Tests;

public class KeyTests : SessionTest
{
    private static Chord K(string text) => Chord.Parse(text)!.Value;
    private static KeyProblem? Check(Command c, string keys) => Keymap.Default.Check(c, K(keys));

    [Fact] public void Shortcuts_read_back_as_they_are_written()
    {
        foreach (var text in new[] { "PrtScn", "Ctrl+Shift+Alt+S", "Esc", "Space", "`", "Ctrl+.", "F5", "Ctrl++", "+", "Shift+Page Up", "Del" }) Assert.Equal(text, K(text).ToString());
        foreach (var text in new[] { "", "Ctrl+", "Ctrl+Shift+", "Banana", "F25" }) Assert.Null(Chord.Parse(text));
    }

    [Fact] public void The_defaults_are_allowed_and_never_clash()
    {
        foreach (var e in Keymap.All) Assert.Null(Keymap.Default.Check(e.Command, Keymap.Default[e.Command]!.Value));
    }

    [Fact] public void A_card_can_use_a_key_by_itself_even_one_a_tool_uses()
    {
        Assert.Null(Check(Command.CardCopy, "C"));
        Assert.Null(Check(Command.CardAgain, "R"));
        Assert.True(K("C").Types); Assert.True(K("Shift+C").Types); Assert.True(K("Space").Types);
        foreach (var text in new[] { "Ctrl+C", "Esc", "F5", "PrtScn", "Alt+C" }) Assert.False(K(text).Types);
    }

    [Fact] public void A_key_already_in_use_says_what_for_and_moves_only_when_told_to()
    {
        var problem = Check(Command.Arrow, "R");
        Assert.Equal(Command.Rectangle, problem?.Other); Assert.False(problem!.Blocked);
        var map = Keymap.Default.With(Command.Arrow, K("R"));
        Assert.Equal("R", map.Label(Command.Arrow)); Assert.Equal("", map.Label(Command.Rectangle));
    }

    [Fact] public void A_shortcut_that_works_anywhere_clashes_with_the_capture_screen_and_the_card()
    {
        Assert.Equal(Command.TakeRegionToo, Check(Command.CardCopy, "Ctrl+Shift+Alt+S")?.Other);
        Assert.Equal(Command.TakeRegionToo, Check(Command.Blur, "Ctrl+Shift+Alt+S")?.Other);
        var map = Keymap.Default.With(Command.TakeRegion, K("Ctrl+C"));
        Assert.Null(map[Command.Copy]); Assert.Null(map[Command.CardCopy]);
    }

    [Fact] public void Taking_a_screenshot_never_steals_a_key_people_type_with()
    {
        foreach (var text in new[] { "C", "Shift+C", "Space", "Enter", "Esc", "Left" }) Assert.True(Check(Command.TakeRegion, text)!.Blocked, text);
        foreach (var text in new[] { "Ctrl+Q", "F5", "Alt+Q" }) Assert.False(Check(Command.TakeRegion, text)!.Blocked, text);
        foreach (var text in new[] { "Pause", "Ctrl+Shift+4", "Ctrl+Alt+Q", "Ctrl+F5" }) Assert.Null(Check(Command.TakeRegion, text));
        Assert.Equal(Keymap.Default, Keymap.Default.With(Command.TakeRegion, K("C")));
    }

    [Fact] public void Windows_keys_and_the_ways_out_stay_put()
    {
        foreach (var c in new[] { Command.TakeRegion, Command.Arrow, Command.CardCopy })
            foreach (var text in new[] { "Alt+Tab", "Alt+F4", "Ctrl+Alt+Del", "Ctrl+Shift+Esc" }) Assert.True(Check(c, text)!.Blocked, text);
        Assert.True(Check(Command.Arrow, "Esc")!.Blocked); Assert.True(Check(Command.Arrow, "Shift+Up")!.Blocked);
        Assert.True(Check(Command.TakeRegion, "F12")!.Blocked); Assert.Null(Check(Command.CardClose, "Esc"));
    }

    [Fact] public void Changed_keys_work_on_the_capture_screen_and_the_old_ones_stop()
    {
        var s = Start(keys: Keymap.Default.With(Command.Arrow, K("Q")).With(Command.Undo, K("Ctrl+U")));
        Assert.False(s.Key("a")); s.Key("q"); Assert.Equal(Tool.Arrow, s.Tool);
        Drag(s, At(10, 10), At(200, 100)); Assert.False(s.Key("z", Ctrl)); s.Key("u", Ctrl); Assert.Empty(s.Marks);
    }

    [Fact] public void Spare_keys_give_way_to_anything_they_are_set_for()
    {
        var s = Start(); s.Key("e"); Assert.Equal(Tool.Ellipse, s.Tool);
        s = Start(keys: Keymap.Default.With(Command.Eyedropper, K("E"))); s.Key("e"); Assert.Equal(Tool.Eyedropper, s.Tool);
        Assert.Equal(Command.Redo, Keymap.Default.Find(Scope.Capture, K("Ctrl+Shift+Z")));
        Assert.Null(Keymap.Default.With(Command.Ellipse, null).Find(Scope.Capture, K("E")));
    }

    [Fact] public void Shift_makes_no_difference_unless_a_shortcut_asks_for_it()
    {
        Assert.Equal(Command.Rectangle, Keymap.Default.Find(Scope.Capture, K("Shift+R")));
        var map = Keymap.Default.With(Command.Arrow, K("Shift+R"));
        Assert.Equal(Command.Arrow, map.Find(Scope.Capture, K("Shift+R"))); Assert.Equal(Command.Rectangle, map.Find(Scope.Capture, K("R")));
    }

    [Fact] public void Changes_survive_being_saved_even_a_swap()
    {
        var map = Keymap.Default.With(Command.Arrow, K("R")).With(Command.Rectangle, K("A")).With(Command.CardCopy, K("C")).With(Command.TakeMonitor, null);
        var back = Settings.Read(new JsonObject { ["keys"] = map.Write() }.ToJsonString()).Keys;
        foreach (var e in Keymap.All) Assert.Equal(map.Label(e.Command), back.Label(e.Command));
        Assert.Equal(4, map.Write().Count);
    }

    [Fact] public void Damaged_or_clashing_saved_keys_do_no_harm()
    {
        var map = Settings.Read("""{"keys":{"arrow":"Banana","line":5,"takeRegion":"C","blur":"Q","redact":"Q","nonsense":"X"}}""").Keys;
        Assert.Equal("A", map.Label(Command.Arrow)); Assert.Equal("L", map.Label(Command.Line)); Assert.Equal("PrtScn", map.Label(Command.TakeRegion));
        Assert.Single(new[] { Command.Blur, Command.Redact }, c => map.Label(c) == "Q");
    }
}
