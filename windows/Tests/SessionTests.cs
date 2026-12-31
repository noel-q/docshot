using DocShot.Core;
using Xunit;
using static DocShot.Core.Marks;

namespace DocShot.Tests;

public abstract class SessionTest
{
    protected static readonly Box Desktop = new(0, 0, 3840, 1080), Left = new(0, 0, 1920, 1080), Right = new(1920, 0, 1920, 1080);
    protected static readonly Box Front = new(100, 100, 800, 600), Back = new(50, 50, 1000, 900);
    protected static readonly Mods Shift = new(Shift: true), Ctrl = new(Ctrl: true), Alt = new(Alt: true), CtrlShift = new(true, true);
    protected static Pt At(double x, double y) => new(x, y);

    protected static CaptureSession Start(bool keep = false, Box[]? windows = null, IReadOnlyList<Mark>? previous = null, Keymap? keys = null) => new(new()
    {
        Desktop = Desktop, Monitors = [Left, Right], Windows = windows ?? [Front, Back], KeepRegion = keep, Pointer = At(3000, 500),
        Measure = (text, style) => new(text.Length * style.TextSize, style.TextSize), Previous = previous ?? [], Keys = keys ?? Keymap.Default,
    });

    protected static void Drag(CaptureSession s, Pt a, Pt b, Mods mods = default) { s.Press(a, mods); s.Move(b, mods); s.Release(b, mods); }
    protected static bool Done(CaptureSession s) => s.Outcome is { Done: true };
    protected static Box Rect(CaptureSession s, int i = 0) => Assert.IsType<BoxMark>(s.Marks[i]).Rect;
    protected static void Near(Pt a, Pt b) => Assert.True(Geometry.Distance(a, b) < 0.01, $"{a} is not {b}");
}

public class RegionTests : SessionTest
{
    [Fact] public void Letting_go_finishes_the_capture()
    {
        var s = Start(); Drag(s, At(300, 200), At(100, 50));
        Assert.Equal(new Outcome(FinishAction.Finish, new(100, 50, 200, 150)), s.Outcome);
    }
    [Fact] public void Can_cross_monitors() { var s = Start(); Drag(s, At(1900, 10), At(1950, 60)); Assert.Equal(50, s.Outcome!.Region.Width); }
    [Fact] public void A_click_takes_the_front_window()
    {
        var s = Start(); s.Move(At(200, 200)); Assert.Equal(Front, s.Hover);
        Drag(s, At(200, 200), At(202, 201)); Assert.Equal(Front, s.Outcome!.Region);
    }
    [Fact] public void A_click_on_nothing_keeps_the_capture_going()
    {
        var s = Start(); Drag(s, At(3000, 500), At(3000, 500));
        Assert.Null(s.Outcome); Assert.Null(s.Region);
    }
    [Fact] public void A_window_partly_off_the_desktop_is_cut_to_it()
    {
        var s = Start(windows: [new(-50, -20, 200, 100)]); Drag(s, At(10, 10), At(10, 10));
        Assert.Equal(new Box(0, 0, 150, 80), s.Outcome!.Region);
    }
    [Fact] public void Shift_makes_a_square_even_at_the_edge()
    {
        var s = Start(true); Drag(s, At(100, 1000), At(400, 1040), Shift);
        Assert.Equal(new Box(100, 1000, 80, 80), s.Region);
    }
    [Fact] public void Ctrl_moves_the_region_while_it_is_being_drawn()
    {
        var s = Start(true); s.Press(At(100, 100)); s.Move(At(200, 200)); s.Move(At(250, 230), Ctrl);
        Assert.Equal(new Box(150, 130, 100, 100), s.Region);
        s.Move(At(260, 240)); s.Release(At(260, 240));
        Assert.Equal(new Box(150, 130, 110, 110), s.Region);
    }
    [Fact] public void Alt_keeps_the_region_open_then_handles_moving_and_Enter_work()
    {
        var s = Start(); Drag(s, At(100, 100), At(300, 300), Alt); Assert.Null(s.Outcome);
        Drag(s, At(300, 300), At(400, 350)); Assert.Equal(new Box(100, 100, 300, 250), s.Region);
        Drag(s, At(200, 200), At(0, 0)); Assert.Equal(new Box(0, 0, 300, 250), s.Region);
        s.Key("ArrowRight", Shift); Assert.Equal(10, s.Region!.Value.X);
        s.Key("Enter"); Assert.True(Done(s));
    }
    [Fact] public void A_handle_grabbed_off_centre_does_not_jump()
    {
        var s = Start(true); Drag(s, At(100, 100), At(300, 300)); Drag(s, At(303, 298), At(303, 298));
        Assert.Equal(new Box(100, 100, 200, 200), s.Region);
    }
    [Fact] public void Space_takes_everything_and_backtick_the_monitor_under_the_pointer()
    {
        var all = Start(); all.Key(" "); Assert.Equal(Desktop, all.Outcome!.Region);
        var one = Start(); one.Key("`"); Assert.Equal(Right, one.Outcome!.Region);
    }
    [Fact] public void Ctrl_C_and_Ctrl_S_need_a_region()
    {
        var s = Start(); Assert.False(s.Key("c", Ctrl));
        Drag(s, At(0, 0), At(50, 50), Alt); s.Key("s", Ctrl);
        Assert.Equal(FinishAction.Save, s.Outcome!.Action);
    }
}

public class MarkTests : SessionTest
{
    [Fact] public void Draw_first_then_select_and_the_marks_stay()
    {
        var s = Start(); s.Key("a"); Drag(s, At(10, 10), At(200, 100)); Assert.Null(s.Outcome);
        s.Key("Tab"); Drag(s, At(0, 0), At(300, 300)); Assert.True(Done(s)); Assert.Single(s.Marks);
    }
    [Fact] public void A_stray_click_draws_nothing_and_leaves_nothing_to_undo()
    {
        var s = Start(); s.Key("R"); Drag(s, At(10, 10), At(11, 11));
        Assert.Empty(s.Marks); Assert.False(s.CanUndo);
    }
    [Fact] public void Moving_and_repointing_each_undo_in_one_step()
    {
        var s = Start(); s.Key("a"); Drag(s, At(100, 100), At(200, 100));
        s.Key("v"); Drag(s, At(150, 100), At(150, 150)); Drag(s, At(200, 150), At(300, 300));
        (Pt, Pt) Arrow() { var m = Assert.IsType<LineMark>(s.Marks[0]); return (m.From, m.To); }
        Assert.Equal((At(100, 150), At(300, 300)), Arrow());
        s.Undo(); Assert.Equal((At(100, 150), At(200, 150)), Arrow());
        s.Undo(); Assert.Equal((At(100, 100), At(200, 100)), Arrow());
        s.Redo(); Assert.Equal((At(100, 150), At(200, 150)), Arrow());
    }
    [Fact] public void Selecting_without_moving_is_not_an_edit()
    {
        var s = Start(); s.Key("r"); Drag(s, At(10, 10), At(90, 90)); s.Key("v"); Drag(s, At(50, 50), At(50, 50));
        s.Undo(); Assert.Empty(s.Marks);
    }
    [Fact] public void Steps_renumber_when_one_goes()
    {
        var s = Start(); s.Key("n");
        foreach (var x in new[] { 100, 200, 300 }) Drag(s, At(x, 100), At(x, 100));
        s.Secondary(At(200, 100));
        Assert.Equal([1, 2], s.Marks.Select(m => StepNumber(s.Marks, m.Id)));
    }
    [Fact] public void A_new_colour_restyles_the_selected_mark_and_nothing_once_it_is_deselected()
    {
        var s = Start(); s.Key("r"); Drag(s, At(10, 10), At(90, 90));
        s.SetStyle(x => x with { Colour = "#ffffff" }); Assert.Equal("#ffffff", s.Marks[0].Style.Colour);
        s.Key("Escape"); s.SetStyle(x => x with { Colour = "#000000" }); Assert.Equal("#ffffff", s.Marks[0].Style.Colour);
    }
    [Fact] public void Typing_owns_the_keyboard_and_empty_text_is_dropped()
    {
        var s = Start(); s.Key("t"); s.Press(At(50, 50)); Assert.False(s.Key("r"));
        s.FinishText("  "); Assert.Empty(s.Marks);
        s.Press(At(50, 50)); s.FinishText("Hi"); Assert.Single(s.Marks);
    }
}

public class LeavingTests : SessionTest
{
    [Fact] public void Esc_goes_back_one_step_at_a_time()
    {
        var s = Start(true); Drag(s, At(0, 0), At(300, 300));
        s.Key("r"); Drag(s, At(10, 10), At(90, 90)); s.Key("v"); Drag(s, At(50, 50), At(50, 50));
        s.Key("Escape"); Assert.Null(s.SelectedId);
        s.Key("Escape"); Assert.Null(s.Region);
        s.Key("Escape"); Assert.False(s.Outcome!.Done);
    }
    [Fact] public void Esc_during_a_drag_drops_only_the_drag()
    {
        var s = Start(); s.Press(At(0, 0)); s.Move(At(100, 100)); s.Key("Escape");
        Assert.Null(s.Region); Assert.Null(s.Outcome);
        s.Release(At(100, 100)); Assert.Null(s.Outcome);
    }
    [Fact] public void Right_click_on_empty_space_cancels() { var s = Start(); s.Secondary(At(3000, 500)); Assert.False(s.Outcome!.Done); }
}

public class StyleTests : SessionTest
{
    [Fact] public void One_slider_drag_is_one_undo_and_the_next_is_another()
    {
        var s = Start(); s.Key("r"); Drag(s, At(10, 10), At(90, 90)); s.Key("v"); Drag(s, At(50, 50), At(50, 50));
        foreach (var w in new[] { 5, 6, 7 }) s.SetStyle(x => x with { Width = w }, "first");
        foreach (var w in new[] { 8, 9 }) s.SetStyle(x => x with { Width = w }, "second");
        s.Undo(); Assert.Equal(7, s.Marks[0].Style.Width);
        s.Undo(); Assert.Equal(4, s.Marks[0].Style.Width);
    }
    [Fact] public void Options_that_would_do_nothing_are_greyed_out()
    {
        static Option[] Off(ShapeStyle shape) => [.. Styles.Options(MarkKind.Rectangle).Where(o => !Styles.Applies(o, MarkKind.Rectangle, Style.Default with { Shape = shape }))];
        Assert.Equal([Option.Fill], Off(ShapeStyle.Outline));
        Assert.Equal([Option.Fill, Option.Width, Option.Dash], Off(ShapeStyle.Filled));
        Assert.Empty(Off(ShapeStyle.Both));
        Assert.True(Styles.Applies(Option.Width, MarkKind.Arrow, Style.Default with { Shape = ShapeStyle.Filled }));
    }
    [Fact] public void Text_is_measured_again_when_its_size_changes()
    {
        var s = Start(); s.Key("t"); s.Press(At(50, 50)); s.FinishText("Hi");
        s.Key("v"); Drag(s, At(55, 55), At(55, 55)); s.SetStyle(x => x with { TextSize = 50 });
        Assert.Equal(new Extent(100, 50), Assert.IsType<TextMark>(s.Marks[0]).Size);
    }
    [Fact] public void Brackets_change_the_size_that_fits_the_tool_within_limits()
    {
        var s = Start(); Assert.False(s.Key("]"));
        s.Key("a"); s.Key("]"); Assert.Equal(5, s.Style.Width);
        for (var i = 0; i < 20; i++) s.Key("[");
        Assert.Equal(1, s.Style.Width);
        s.Key("b"); s.Key("]"); Assert.Equal(Style.Default.Strength + 1, s.Style.Strength);
    }
    [Fact] public void A_damaged_saved_style_falls_back_piece_by_piece()
    {
        static Style Read(string json) => Styles.Read(System.Text.Json.Nodes.JsonNode.Parse(json));
        Assert.Equal(Style.Default, Styles.Read(null));
        Assert.Equal(Style.Default with { Width = 40, Fill = "#00ff00" },
            Read("""{"colour":"red","width":9999,"dash":"wavy","fill":"#00ff00","shape":"round","bold":1}"""));
    }
    [Fact] public void A_style_survives_being_saved()
    {
        var style = Style.Default with { Dash = Dash.DashDot, Shape = ShapeStyle.Both, Heads = Heads.Open, StepLabels = StepLabels.Letters, TextFill = "#112233", FillOpacity = 0.35, Shadow = true };
        Assert.Equal(style, Styles.Read(System.Text.Json.Nodes.JsonNode.Parse(Styles.Write(style).ToJsonString())));
    }
    [Fact] public void The_eyedropper_keeps_the_selection_and_returns_to_the_tool_before_it()
    {
        var s = Start(); s.Key("r"); Drag(s, At(10, 10), At(90, 90)); s.Key("v"); Drag(s, At(50, 50), At(50, 50));
        s.Key("i"); s.Key("i"); Assert.Equal(MarkKind.Rectangle, s.Selected?.Kind);
        s.Key("Escape"); Assert.Equal(Tool.Select, s.Tool); Assert.Equal(MarkKind.Rectangle, s.Selected?.Kind);
    }
    [Fact] public void Colours_survive_the_trip_through_the_picker()
    {
        foreach (var hex in new[] { "#e63333", "#000000", "#ffffff", "#123456", "#00ff7f", "#8040c0" }) Assert.Equal(hex, Colour.HsvToHex(Colour.HexToHsv(hex)));
        Assert.Equal("#aabbcc", Colour.ParseHex(" #ABC ")); Assert.Null(Colour.ParseHex("12345"));
    }
    [Fact] public void Steps_can_be_lettered() =>
        Assert.Equal(["A", "Z", "AA", "AZ", "BA"], new[] { 1, 26, 27, 52, 53 }.Select(n => StepLabel(n, StepLabels.Letters)));
}

public class CaptureAgainTests : SessionTest
{
    private static CaptureSession Finished()
    {
        var s = Start(); s.Key("a"); Drag(s, At(10, 10), At(200, 100)); s.Key("r"); Drag(s, At(300, 300), At(400, 400));
        s.Key("Tab"); Drag(s, At(1000, 0), At(1200, 300));
        return s;
    }
    [Fact] public void Keeps_every_mark_still_editable_and_undoable()
    {
        var s = Start(); s.Resume(Finished().Snapshot(), edit: false);
        Assert.Null(s.Region); Assert.Equal(Tool.Region, s.Tool);
        s.Key("v"); Drag(s, At(350, 350), At(360, 350)); Assert.Equal(310, Rect(s, 1).X);
        s.Undo(); s.Undo(); Assert.Single(s.Marks);
        s.Key("Tab"); Drag(s, At(0, 0), At(500, 500)); Assert.True(Done(s));
    }
    [Fact] public void New_marks_never_share_an_id_with_old_ones()
    {
        var s = Start(); s.Resume(Finished().Snapshot(), edit: false); s.Key("l"); Drag(s, At(600, 600), At(700, 700));
        Assert.Equal(3, s.Marks.Select(m => m.Id).Distinct().Count());
    }
    [Fact] public void Leaves_the_finished_capture_alone_so_cancelling_loses_nothing()
    {
        Snapshot before = Finished().Snapshot(); var s = Start(); s.Resume(before, edit: false);
        s.Key("v"); Drag(s, At(350, 350), At(350, 350)); s.Key("Delete");
        Assert.Single(s.Marks); Assert.Equal(2, before.Marks.Count);
    }
    [Fact] public void Edit_keeps_the_region()
    {
        var s = Start(); s.Resume(Finished().Snapshot(), edit: true);
        Assert.Equal(1000, s.Region?.X); Assert.Equal(Tool.Select, s.Tool); Assert.True(s.Key("Enter"));
    }
    [Fact] public void G_brings_the_last_drawings_onto_a_new_capture_once()
    {
        var s = Start(previous: Finished().Marks); s.Key("g"); s.Key("g"); Assert.Equal(2, s.Marks.Count);
        s.Undo(); Assert.Empty(s.Marks);
    }
    [Fact] public void Text_can_be_changed_and_clearing_it_removes_it()
    {
        var s = Start(); s.Key("t"); s.Press(At(50, 50)); s.FinishText("Hi");
        s.Key("Escape"); Assert.False(s.EditText(At(55, 55)));
        s.Key("v"); Assert.True(s.EditText(At(55, 55)));
        s.FinishText("Hello"); Assert.Equal("Hello", Assert.IsType<TextMark>(s.Marks[0]).Text);
        s.EditText(At(55, 55)); s.FinishText(""); Assert.Empty(s.Marks);
    }
}

public class SettingsTests
{
    [Fact] public void Copying_is_on_unless_it_was_turned_off_and_damage_is_ignored()
    {
        foreach (var text in new[] { null, "", "{oops", "5", """{"copyAutomatically":"no"}""" }) Assert.True(Settings.Read(text).CopyAutomatically);
        Assert.False(Settings.Read("""{"copyAutomatically":false}""").CopyAutomatically);
        Assert.False(Settings.Read(null).CardTakesKeyboard); Assert.True(Settings.Read("""{"cardTakesKeyboard":true}""").CardTakesKeyboard);
    }
    [Fact] public void The_card_shows_for_8_seconds_unless_a_sensible_time_was_set()
    {
        foreach (var text in new[] { null, """{"cardSeconds":0}""", """{"cardSeconds":"5"}""", """{"cardSeconds":9999}""" }) Assert.Equal(8, Settings.Read(text).CardSeconds);
        Assert.Equal(20, Settings.Read("""{"cardSeconds":20}""").CardSeconds);
    }
}

public class AppearanceTests
{
    [Fact] public void The_theme_follows_Windows_and_the_accent_is_our_own_unless_changed()
    {
        foreach (var text in new[] { null, "{}", """{"theme":"blue","accent":"red"}""", """{"theme":5,"accent":7}""" })
            Assert.Equal((ThemeChoice.System, null), (Settings.Read(text).Theme, Settings.Read(text).Accent));
        var s = Settings.Read("""{"theme":"dark","accent":"#1aa7ff"}""");
        Assert.Equal((ThemeChoice.Dark, "#1aa7ff"), (s.Theme, s.Accent));
    }
    [Fact] public void Colours_mix_part_of_the_way()
    {
        Assert.Equal("#808080", Colour.Mixed("#000000", "#ffffff", 0.5)); Assert.Equal("#123456", Colour.Mixed("#123456", "#ffffff", 0));
    }
}

public class JustDrawnTests : SessionTest
{
    [Fact] public void Is_selected_and_the_next_one_takes_over()
    {
        var s = Start(); s.Key("r"); Drag(s, At(100, 100), At(300, 300)); Assert.Equal(s.Marks[0].Id, s.SelectedId);
        Drag(s, At(500, 500), At(600, 600));
        Assert.Equal(2, s.Marks.Count); Assert.Equal(s.Marks[1].Id, s.SelectedId); Assert.Equal(Tool.Rectangle, s.Tool);
    }
    [Fact] public void Is_resized_by_its_handle_and_moved_by_its_edge()
    {
        var s = Start(); s.Key("r"); Drag(s, At(100, 100), At(300, 300));
        Drag(s, At(300, 300), At(400, 350)); Assert.Equal(new Box(100, 100, 300, 250), Rect(s));
        Drag(s, At(100, 180), At(110, 180)); Assert.Equal(new Box(110, 100, 300, 250), Rect(s));
        Assert.Single(s.Marks);
    }
    [Fact] public void Leaves_room_to_draw_inside_an_outline_but_a_filled_one_moves()
    {
        var s = Start(); s.Key("r"); Drag(s, At(100, 100), At(300, 300)); Drag(s, At(150, 150), At(200, 200)); Assert.Equal(2, s.Marks.Count);
        s.SetStyle(x => x with { Shape = ShapeStyle.Filled }); Drag(s, At(175, 175), At(185, 175));
        Assert.Equal(2, s.Marks.Count); Assert.Equal(160, Rect(s, 1).X);
        Drag(s, At(185, 175), At(230, 230), Ctrl); Assert.Equal(3, s.Marks.Count);
    }
    [Fact] public void Does_not_catch_the_next_pen_stroke()
    {
        var s = Start(); s.Key("f"); Drag(s, At(100, 100), At(150, 150)); Drag(s, At(125, 125), At(180, 100)); Assert.Equal(2, s.Marks.Count);
    }
    [Fact] public void A_click_elsewhere_only_deselects()
    {
        var s = Start(); s.Key("r"); Drag(s, At(100, 100), At(300, 300)); Drag(s, At(600, 600), At(600, 600));
        Assert.Null(s.SelectedId); Assert.Single(s.Marks);
    }
}

public class RotationTests : SessionTest
{
    private static CaptureSession Box(Pt turnTo, Mods mods = default)
    {
        var s = Start(); s.Key("r"); Drag(s, At(200, 200), At(400, 300)); Drag(s, At(300, 172), turnTo, mods);
        return s;
    }
    [Fact] public void The_handle_turns_a_box_and_undo_turns_it_back_in_one_step()
    {
        var s = Box(At(500, 252)); Near(Corners(s.Marks[0])[0], At(350, 150));
        s.Undo(); Near(Corners(s.Marks[0])[0], At(200, 200));
    }
    [Fact] public void Shift_turns_in_steps_of_15_degrees() =>
        Assert.Equal(30, Math.Round(AngleOf(Box(At(345, 180), Shift).Marks[0]) * 180 / Math.PI));
    [Fact] public void Resizing_a_turned_box_keeps_the_opposite_corner_still()
    {
        var s = Box(At(340, 180)); var before = Corners(s.Marks[0]);
        Drag(s, before[2], At(500, 450)); var after = Corners(s.Marks[0]);
        Near(after[0], before[0]); Near(after[2], At(500, 450));
    }
    [Fact] public void A_turned_box_is_picked_up_where_it_is_seen()
    {
        var s = Box(At(500, 252)); s.Key("v"); Drag(s, At(210, 210), At(210, 210)); Assert.Null(s.SelectedId);
        Drag(s, At(300, 340), At(300, 340)); Assert.NotNull(s.SelectedId);
    }
    [Fact] public void The_handle_goes_below_a_box_at_the_top_of_the_screen()
    {
        var s = Start(); s.Key("r"); Drag(s, At(200, 5), At(400, 105));
        Assert.Equal((Handle.Turn, At(300, 133)), MarkHandles(s.Marks[0])[^1]);
    }
    [Fact] public void Turned_text_keeps_its_corner_when_its_size_changes()
    {
        var s = Start(); s.Key("t"); s.Press(At(500, 500)); s.FinishText("Hello");
        var turn = MarkHandles(s.Marks[0])[0].At; Drag(s, turn, At(turn.X + 60, turn.Y + 20));
        var before = Corners(s.Marks[0])[0]; s.Key(".", CtrlShift); Near(Corners(s.Marks[0])[0], before);
    }
    [Fact] public void Ctrl_with_angle_brackets_steps_through_the_sizes_in_Word_for_text_only()
    {
        var s = Start(); s.Key("r"); Assert.False(s.Key(".", CtrlShift));
        s.Key("t"); s.Press(At(50, 50)); s.FinishText("Hi");
        double Size() => s.Marks[0].Style.TextSize;
        s.Key(".", CtrlShift); Assert.Equal(28, Size());
        s.Key(".", Ctrl); Assert.Equal(36, Size());
        s.Key(",", CtrlShift); s.Key(",", Ctrl); Assert.Equal(26, Size());
        for (var i = 0; i < 40; i++) s.Key(".", Ctrl);
        Assert.Equal(120, Size());
    }
}
