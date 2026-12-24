using static DocShot.Core.Geometry;
using static DocShot.Core.Marks;

namespace DocShot.Core;

public enum Tool { Region, Select, Eyedropper, Rectangle, Ellipse, Redact, Blur, Pixelate, Arrow, Line, Pen, Highlight, Text, Step }
/// <summary><c>Finish</c> lets the pressed shortcut decide what happens; the others were asked for by key or button.</summary>
public enum FinishAction { Finish, Copy, Save, Pin }
/// <summary>A null action means the capture was cancelled.</summary>
public sealed record Outcome(FinishAction? Action, Box Region)
{
    public bool Done => Action is not null;
}
public readonly record struct Mods(bool Shift = false, bool Ctrl = false, bool Alt = false);

public sealed record Setup
{
    public required Box Desktop { get; init; }
    public required IReadOnlyList<Box> Monitors { get; init; }
    /// <summary>Front to back, so the first one under the pointer is the one the user sees.</summary>
    public required IReadOnlyList<Box> Windows { get; init; }
    /// <summary>Leaves the region open to adjust and draw on, instead of finishing when the button is let go.</summary>
    public bool KeepRegion { get; init; }
    public required Pt Pointer { get; init; }
    /// <summary>The style to start with, usually the last one used.</summary>
    public Style Style { get; init; } = Style.Default;
    /// <summary>Measures text as it will be drawn.</summary>
    public required Func<string, Style, Extent> Measure { get; init; }
    /// <summary>Marks from the capture before, for <c>BringBack</c>.</summary>
    public IReadOnlyList<Mark> Previous { get; init; } = [];
}

/// <summary>Everything drawn so far with its undo history, so a finished capture can be opened again.</summary>
public sealed record Snapshot(IReadOnlyList<Mark> Marks, IReadOnlyList<IReadOnlyList<Mark>> Undo, IReadOnlyList<IReadOnlyList<Mark>> Redo, Box? Region);

/// <summary>
/// One press of the capture shortcut, from the frozen picture to a finished region or a cancel.
/// Holds no pixels and touches no window, so every rule about keys and dragging is tested directly.
/// </summary>
public sealed class CaptureSession
{
    public static readonly IReadOnlyDictionary<string, Tool> ToolKeys = new Dictionary<string, Tool>
    {
        ["v"] = Tool.Select, ["r"] = Tool.Rectangle, ["o"] = Tool.Ellipse, ["e"] = Tool.Ellipse, ["a"] = Tool.Arrow, ["l"] = Tool.Line, ["f"] = Tool.Pen,
        ["t"] = Tool.Text, ["n"] = Tool.Step, ["h"] = Tool.Highlight, ["x"] = Tool.Redact, ["b"] = Tool.Blur, ["p"] = Tool.Pixelate, ["i"] = Tool.Eyedropper,
    };

    /// <summary>A press that moves less than this is a click.</summary>
    private const double Click = 5;
    private const double Grab = 8;

    private abstract record Drag;
    private sealed record NewRegion(Pt Start, Pt Last) : Drag;
    private sealed record MoveRegion(Pt Last) : Drag;
    private sealed record SizeRegion(Handle Handle, Pt Start, Box From) : Drag;
    private sealed record DrawMark(Pt Start) : Drag;
    private abstract record MarkDrag(Pt Start, Mark From) : Drag;
    private sealed record MoveMark(Pt Start, Mark From) : MarkDrag(Start, From);
    private sealed record TurnMark(Pt Start, Mark From) : MarkDrag(Start, From);
    private sealed record SizeMark(Handle Handle, Pt Start, Mark From) : MarkDrag(Start, From);

    public Tool Tool { get; private set; } = Tool.Region;
    public Box? Region { get; private set; }
    public Box? Hover { get; private set; }
    public IReadOnlyList<Mark> Marks { get; private set; } = [];
    /// <summary>The mark being drawn. It joins <c>Marks</c> when the button is let go.</summary>
    public Mark? Draft { get; private set; }
    public int? SelectedId { get; private set; }
    public Style Style { get; private set; }
    public bool KeepRegion { get; set; }
    public Pt Pointer { get; private set; }
    /// <summary>Where text is being typed; the view shows a text field there.</summary>
    public Pt? TypingAt { get; private set; }
    /// <summary>The text being changed, when typing started on one that exists.</summary>
    public TextMark? TypingOver { get; private set; }
    public Outcome? Outcome { get; private set; }
    public Setup Setup { get; }

    private Drag? drag;
    private readonly Stack<IReadOnlyList<Mark>> undoStack = new(), redoStack = new();
    private int nextId = 1;
    private Tool beforeEyedropper = Tool.Region;
    private string? styleGroup;

    public CaptureSession(Setup setup)
    {
        Setup = setup;
        Pointer = setup.Pointer;
        Style = setup.Style;
        KeepRegion = setup.KeepRegion;
        UpdateHover();
    }

    public bool Dragging => drag is not null;
    public bool DrawingRegion => drag is NewRegion;
    public bool Turning => drag is TurnMark;
    public Mark? Selected => SelectedId is { } id ? Marks.FirstOrDefault(m => m.Id == id) : null;
    /// <summary>The kind whose options to show: the selected mark's, otherwise the active tool's.</summary>
    public MarkKind? StyledKind => Selected?.Kind ?? KindOf(Tool == Tool.Eyedropper ? beforeEyedropper : Tool);
    public Style ShownStyle => Selected?.Style ?? Style;
    public bool CanBringBack => Marks.Count == 0 && Setup.Previous.Count > 0;
    public Box ActiveMonitor => FirstWith(Setup.Monitors, Pointer) ?? Setup.Desktop;
    public bool CanUndo => undoStack.Count > 0;
    public bool CanRedo => redoStack.Count > 0;

    private static MarkKind? KindOf(Tool tool) =>
        tool is Tool.Region or Tool.Select or Tool.Eyedropper ? null : Enum.Parse<MarkKind>(tool.ToString());

    private static Box? FirstWith(IReadOnlyList<Box> all, Pt p)
    {
        foreach (var r in all) if (Contains(r, p)) return r;
        return null;
    }

    // Pointer

    /// <summary>Ctrl draws a new mark even on top of the one just drawn.</summary>
    public void Press(Pt p, Mods mods = default)
    {
        if (Outcome is not null || drag is not null) return;
        Pointer = p;
        if (Tool == Tool.Region) { PressRegion(p); return; }
        if (Tool == Tool.Select) { PressSelect(p); return; }
        // The view reads the colour from the picture; there are no pixels here.
        if (Tool == Tool.Eyedropper) return;
        // The mark just drawn is still selected, so it can be adjusted before drawing the next one elsewhere.
        if (!mods.Ctrl && (PressHandle(p) || PressSelected(p))) return;
        SelectedId = null;
        var id = nextId++;
        var kind = KindOf(Tool)!.Value;
        switch (Tool)
        {
            case Tool.Text: TypingAt = p; return;
            case Tool.Step: Commit([.. Marks, new StepMark(id, Style, p)]); SelectedId = id; return;
            case Tool.Arrow or Tool.Line: Draft = new LineMark(id, kind, Style, p, p); break;
            case Tool.Pen or Tool.Highlight: Draft = new PathMark(id, kind, Style, [p]); break;
            default: Draft = new BoxMark(id, kind, Style, new(p.X, p.Y, 0, 0), 0); break;
        }
        drag = new DrawMark(p);
    }

    public void Move(Pt p, Mods mods = default)
    {
        if (Outcome is not null) return;
        Pointer = p;
        var desktop = Setup.Desktop;
        switch (drag)
        {
            case null: UpdateHover(); return;
            case NewRegion d:
                if (mods.Ctrl && Region is { } now)
                {
                    // Ctrl carries the region along instead of resizing it; the start corner goes with it.
                    var next = MoveWithin(now, p.X - d.Last.X, p.Y - d.Last.Y, desktop);
                    d = d with { Start = new(d.Start.X + next.X - now.X, d.Start.Y + next.Y - now.Y) };
                    Region = next;
                }
                else Region = Clip(RectFrom(d.Start, mods.Shift ? SquareInside(d.Start, p) : p), desktop);
                drag = d with { Last = p };
                return;
            case MoveRegion d:
                Region = MoveWithin(Region!.Value, p.X - d.Last.X, p.Y - d.Last.Y, desktop);
                drag = new MoveRegion(p);
                return;
            case SizeRegion d:
                Region = Clip(ResizeRect(d.From, d.Handle, Carried(HandlePoints(d.From).First(h => h.Handle == d.Handle).At, d.Start, p)), desktop) ?? Region;
                return;
            case DrawMark d: Draft = Drawn(Draft!, d.Start, p, mods); return;
            case MoveMark d: Replace(Moved(d.From, p.X - d.Start.X, p.Y - d.Start.Y)); return;
            case TurnMark d:
                var about = Centre(Bounds(d.From));
                Replace(TurnedTo(d.From, AngleOf(d.From) + AngleTo(about, p) - AngleTo(about, d.Start), mods.Shift));
                return;
            case SizeMark d: Replace(Resized(d.From, d.Handle, Carried(MarkHandles(d.From).First(h => h.Handle == d.Handle).At, d.Start, p))); return;
        }
    }

    public void Release(Pt p, Mods mods = default)
    {
        if (Outcome is not null || drag is null) return;
        Move(p, mods);
        var d = drag;
        drag = null;
        switch (d)
        {
            case NewRegion:
                if (Region is not { } r || (r.Width < Click && r.Height < Click)) Region = WindowAt(p);
                Hover = null;
                if (Region is not null && !KeepRegion && !mods.Alt) Finish(FinishAction.Finish);
                else UpdateHover();
                return;
            case DrawMark:
                var mark = Draft!;
                Draft = null;
                var size = Bounds(mark);
                if (Math.Max(size.Width, size.Height) >= Click) { Commit([.. Marks, mark]); SelectedId = mark.Id; }
                return;
            case MarkDrag m when Distance(p, m.Start) > 0:
                // The drag changed the mark live; undo has to go back to how it was before.
                var after = Marks;
                Marks = [.. after.Select(x => x.Id == m.From.Id ? m.From : x)];
                Commit(after);
                return;
        }
    }

    /// <summary>Right-click removes the mark under it, then an open region, and otherwise cancels.</summary>
    public void Secondary(Pt p)
    {
        if (Outcome is not null) return;
        if (drag is not null) { AbandonDrag(); return; }
        if (MarkAt(Marks, p, Grab) is { } mark) Remove(mark.Id);
        else if (Region is not null) ClearRegion();
        else Cancel();
    }

    // Keys

    /// <summary>Returns true when the key meant something here. Keys are named as they are typed, or as Escape, Enter and so on.</summary>
    public bool Key(string key, Mods mods = default)
    {
        if (Outcome is not null || TypingAt is not null) return false;
        var k = key.Length == 1 ? key.ToLowerInvariant() : key;
        if (mods.Ctrl)
        {
            switch (k)
            {
                // Word's keys are Ctrl+Shift+> and Ctrl+Shift+<. They work without Shift too.
                case ">" or ".": return ResizeText(1);
                case "<" or ",": return ResizeText(-1);
                case "z": if (mods.Shift) Redo(); else Undo(); return true;
                case "y": Redo(); return true;
                case "c": return Finish(FinishAction.Copy);
                case "s": return Finish(FinishAction.Save);
                case "p": return Finish(FinishAction.Pin);
            }
            return false;
        }
        if (mods.Alt) return false;
        var step = mods.Shift ? 10 : 1;
        switch (k)
        {
            case "Escape": Escape(); return true;
            case "Enter": return Finish(FinishAction.Finish);
            case "Tab": SetTool(Tool.Region); return true;
            case " ": Region = Setup.Desktop; return Finish(FinishAction.Finish);
            case "`": Region = ActiveMonitor; return Finish(FinishAction.Finish);
            case "Delete" or "Backspace":
                if (SelectedId is { } id) Remove(id);
                else if (Region is not null) ClearRegion();
                return true;
            case "ArrowLeft": return Nudge(-step, 0);
            case "ArrowRight": return Nudge(step, 0);
            case "ArrowUp": return Nudge(0, -step);
            case "ArrowDown": return Nudge(0, step);
            case "[" or "]": return ResizeStyle(k == "]" ? 1 : -1);
            case "g": BringBack(); return true;
        }
        if (!ToolKeys.TryGetValue(k, out var tool)) return false;
        SetTool(tool);
        return true;
    }

    public void SetTool(Tool tool)
    {
        if (drag is not null) AbandonDrag();
        if (tool == Tool.Eyedropper) { if (Tool != Tool.Eyedropper) beforeEyedropper = Tool; }
        else if (tool != Tool.Select) SelectedId = null;
        Tool = tool;
        UpdateHover();
    }

    /// <summary>
    /// Sets the style for the next mark, and for the selected one. Changes that share a <c>group</c>, such as one drag of a
    /// slider, undo together.
    /// </summary>
    public void SetStyle(Func<Style, Style> change, string? group = null)
    {
        Style = change(Style);
        if (Selected is not { } m || drag is not null) return;
        var style = change(m.Style);
        if (style == m.Style) return;
        var next = m is TextMark t ? Reworded(t, t.Text, style, Setup.Measure(t.Text, style)) : m with { Style = style };
        if (group is not null && group == styleGroup) { Replace(next); return; }
        Commit([.. Marks.Select(x => x.Id == m.Id ? next : x)]);
        styleGroup = group;
    }

    /// <summary>Ends typing. Clearing an existing text removes it.</summary>
    public void FinishText(string text)
    {
        var at = TypingAt;
        // Its style may have changed while typing, so take the mark as it is now.
        var over = TypingOver is { } was ? Marks.FirstOrDefault(m => m.Id == was.Id) as TextMark : null;
        TypingAt = null;
        TypingOver = null;
        if (at is null) return;
        var empty = string.IsNullOrWhiteSpace(text);
        if (over is not null)
        {
            if (empty) Remove(over.Id);
            else if (text != over.Text) Commit([.. Marks.Select(m => m.Id == over.Id ? Reworded(over, text, over.Style, Setup.Measure(text, over.Style)) : m)]);
        }
        else if (!empty)
        {
            var id = nextId++;
            Commit([.. Marks, new TextMark(id, Style, at.Value, text, Setup.Measure(text, Style), 0)]);
            SelectedId = id;
        }
    }

    /// <summary>One of Word's steps up or down, for the text being typed, the selected text or the next one.</summary>
    public bool ResizeText(int direction)
    {
        if (StyledKind != MarkKind.Text) return false;
        var size = Styles.NextTextSize(ShownStyle.TextSize, direction);
        SetStyle(s => s with { TextSize = size });
        return true;
    }

    private bool ResizeStyle(int direction)
    {
        if (StyledKind is not { } kind || Styles.SizeOption(kind) is not { } option) return false;
        var v = Styles.ClampOption(option, ShownStyle.Get(option) + direction * (option == NumberOption.TextSize ? 2 : 1));
        SetStyle(s => s.With(option, v));
        return true;
    }

    /// <summary>Opens a text again, as double-clicking it does.</summary>
    public bool EditText(Pt p)
    {
        if (MarkAt(Marks, p, Grab) is not TextMark m || (Tool != Tool.Select && m.Id != SelectedId)) return false;
        drag = null;
        SelectedId = m.Id;
        TypingAt = m.At;
        TypingOver = m;
        return true;
    }

    /// <summary>Ends the eyedropper and goes back to the tool before it.</summary>
    public void LeaveEyedropper()
    {
        if (Tool == Tool.Eyedropper) { Tool = beforeEyedropper; UpdateHover(); }
    }

    /// <summary>Puts the last capture's marks on this one, as one step that can be undone.</summary>
    public void BringBack()
    {
        if (CanBringBack) Commit([.. Setup.Previous.Select(m => m with { Id = nextId++ })]);
    }

    /// <summary>The stacks are kept newest first.</summary>
    public Snapshot Snapshot() => new(Marks, [.. undoStack], [.. redoStack], Region);

    /// <summary>Carries on from a finished capture. With <c>edit</c> it keeps its region; otherwise it asks for a new one.</summary>
    public void Resume(Snapshot from, bool edit)
    {
        Marks = from.Marks;
        undoStack.Clear();
        redoStack.Clear();
        foreach (var marks in from.Undo.Reverse()) undoStack.Push(marks);
        foreach (var marks in from.Redo.Reverse()) redoStack.Push(marks);
        nextId = 1 + from.Undo.Concat(from.Redo).Append(from.Marks).SelectMany(m => m).Select(m => m.Id).DefaultIfEmpty(0).Max();
        Region = edit ? from.Region : null;
        SetTool(edit ? Tool.Select : Tool.Region);
    }

    public void Undo() => Step(undoStack, redoStack);
    public void Redo() => Step(redoStack, undoStack);

    public bool Finish(FinishAction action)
    {
        if (Region is not { } region || Outcome is not null) return false;
        Outcome = new(action, region);
        return true;
    }

    public void Cancel() => Outcome = new(null, default);

    /// <summary>What a press at the pointer would do, for the cursor.</summary>
    public Handle HandleAt(Pt p)
    {
        if (Tool == Tool.Region && Region is { } region)
            return RegionHandle(p) is var h and not Handle.None ? h : Contains(region, p) ? Handle.Move : Handle.None;
        if (Tool is Tool.Region or Tool.Eyedropper) return Handle.None;
        var m = Selected;
        if (m is not null && HandleOf(m, p) is var handle and not Handle.None) return handle;
        return (Tool == Tool.Select ? MarkAt(Marks, p, Grab) is not null : m is not null && Grips(m, p, Grab)) ? Handle.Move : Handle.None;
    }

    // Inside

    private void PressRegion(Pt p)
    {
        if (Region is { } region)
        {
            if (RegionHandle(p) is var handle and not Handle.None) { drag = new SizeRegion(handle, p, region); return; }
            if (Contains(region, p)) { drag = new MoveRegion(p); return; }
        }
        Region = null;
        drag = new NewRegion(p, p);
    }

    private void PressSelect(Pt p)
    {
        if (PressHandle(p)) return;
        var mark = MarkAt(Marks, p, Grab);
        SelectedId = mark?.Id;
        if (mark is not null) drag = new MoveMark(p, mark);
    }

    private static Handle HandleOf(Mark m, Pt p) => MarkHandles(m).FirstOrDefault(h => Distance(p, h.At) <= Grab).Handle;

    private bool PressHandle(Pt p)
    {
        if (Selected is not { } from || HandleOf(from, p) is not (var handle and not Handle.None)) return false;
        drag = handle == Handle.Turn ? new TurnMark(p, from) : new SizeMark(handle, p, from);
        return true;
    }

    private bool PressSelected(Pt p)
    {
        if (Selected is not { } from || !Grips(from, p, Grab)) return false;
        drag = new MoveMark(p, from);
        return true;
    }

    private static Mark Drawn(Mark m, Pt start, Pt p, Mods mods) => m switch
    {
        LineMark l => l with { To = mods.Shift ? SnapAngle(start, p) : p },
        PathMark path => path with { Points = mods.Shift ? [start, SnapAngle(start, p)] : [.. path.Points, p] },
        BoxMark b => b with { Rect = RectFrom(start, mods.Shift ? SquareCorner(start, p) : p) },
        _ => m,
    };

    /// <summary>The square's far corner, held inside the desktop so clipping can't make it a rectangle.</summary>
    private Pt SquareInside(Pt a, Pt b)
    {
        var d = Setup.Desktop;
        var c = SquareCorner(a, b);
        var room = Math.Min(c.X < a.X ? a.X - d.X : d.Right - a.X, c.Y < a.Y ? a.Y - d.Y : d.Bottom - a.Y);
        var side = Math.Min(Math.Abs(c.X - a.X), room);
        return new(a.X + (c.X < a.X ? -side : side), a.Y + (c.Y < a.Y ? -side : side));
    }

    private Handle RegionHandle(Pt p) => Region is { } r ? HandlePoints(r).FirstOrDefault(h => Distance(p, h.At) <= Grab).Handle : Handle.None;

    /// <summary>Keeps a handle's offset from the pointer, so grabbing it off centre doesn't make it jump.</summary>
    private static Pt Carried(Pt handle, Pt start, Pt p) => new(handle.X + p.X - start.X, handle.Y + p.Y - start.Y);

    private Box? WindowAt(Pt p) => FirstWith(Setup.Windows, p) is { } w ? Clip(w, Setup.Desktop) : null;

    private void UpdateHover() => Hover = Tool == Tool.Region && Region is null ? WindowAt(Pointer) : null;

    private void ClearRegion() { Region = null; UpdateHover(); }

    private void Escape()
    {
        if (drag is not null) AbandonDrag();
        else if (Tool == Tool.Eyedropper) LeaveEyedropper();
        else if (SelectedId is not null) SelectedId = null;
        else if (Region is not null) ClearRegion();
        else Cancel();
    }

    private void AbandonDrag()
    {
        var d = drag;
        drag = null;
        Draft = null;
        if (d is NewRegion) Region = null;
        if (d is SizeRegion s) Region = s.From;
        if (d is MarkDrag m) Replace(m.From);
        UpdateHover();
    }

    private bool Nudge(double dx, double dy)
    {
        if (Selected is { } m) Commit([.. Marks.Select(x => x.Id == m.Id ? Moved(m, dx, dy) : x)]);
        else if (Region is { } r) Region = MoveWithin(r, dx, dy, Setup.Desktop);
        else return false;
        return true;
    }

    private void Remove(int id)
    {
        Commit([.. Marks.Where(m => m.Id != id)]);
        if (SelectedId == id) SelectedId = null;
    }

    private void Replace(Mark m) => Marks = [.. Marks.Select(x => x.Id == m.Id ? m : x)];

    private void Commit(IReadOnlyList<Mark> marks)
    {
        styleGroup = null;
        undoStack.Push(Marks);
        redoStack.Clear();
        Marks = marks;
    }

    private void Step(Stack<IReadOnlyList<Mark>> from, Stack<IReadOnlyList<Mark>> to)
    {
        if (drag is not null || !from.TryPop(out var marks)) return;
        styleGroup = null;
        to.Push(Marks);
        Marks = marks;
        if (Selected is null) SelectedId = null;
    }
}
