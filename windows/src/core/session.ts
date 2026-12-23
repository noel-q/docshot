import {
  type Point, type Rect, type RegionHandle,
  angleTo, centre, clip, contains, distance, handlePoints, moveWithin, rectFrom, resizeRect, snapAngle, squareCorner,
} from './geometry.ts'
import { type Mark, type MarkHandle, type MarkKind, bounds, angleOf, grips, markAt, markHandles, moved, resized, reworded, turnedTo, type Size } from './marks.ts'
import { DEFAULT_STYLE, type Style, clampOption, nextTextSize, sizeOption } from './style.ts'

export type Tool = 'region' | 'select' | 'eyedropper' | MarkKind
/** `finish` lets the pressed shortcut decide what happens; the others were asked for by key or button. */
export type Action = 'finish' | 'copy' | 'save' | 'pin'
export type Outcome = { kind: 'done'; action: Action; region: Rect } | { kind: 'cancelled' }

export interface Mods { shift?: boolean; ctrl?: boolean; alt?: boolean }
export interface Setup {
  desktop: Rect
  monitors: Rect[]
  /** Front to back, so the first one under the pointer is the one the user sees. */
  windows: Rect[]
  /** Leaves the region open to adjust and draw on, instead of finishing when the button is let go. */
  keepRegion: boolean
  pointer: Point
  /** The style to start with, usually the last one used. */
  style?: Style
  /** Measures text as it will be drawn. */
  measure: (text: string, style: Style) => Size
  /** Marks from the capture before, for `bringBack`. */
  previous?: readonly Mark[]
}

/** Everything drawn so far with its undo history, so a finished capture can be opened again. */
export interface Snapshot {
  marks: readonly Mark[]
  undo: readonly (readonly Mark[])[]
  redo: readonly (readonly Mark[])[]
  region: Rect | null
}

export const TOOL_KEYS: Record<string, Tool> = {
  v: 'select', r: 'rectangle', o: 'ellipse', e: 'ellipse', a: 'arrow', l: 'line', f: 'pen', t: 'text',
  n: 'step', h: 'highlight', x: 'redact', b: 'blur', p: 'pixelate', i: 'eyedropper',
}

/** A press that moves less than this is a click. */
const CLICK = 5
const GRAB = 8

type Drag =
  | { kind: 'newRegion'; start: Point; last: Point }
  | { kind: 'moveRegion'; last: Point }
  | { kind: 'sizeRegion'; handle: RegionHandle; start: Point; from: Rect }
  | { kind: 'draw'; start: Point }
  | { kind: 'moveMark'; start: Point; from: Mark }
  | { kind: 'turnMark'; start: Point; from: Mark }
  | { kind: 'sizeMark'; handle: MarkHandle; start: Point; from: Mark }

/**
 * One press of the capture shortcut, from the frozen picture to a finished region or a cancel.
 * Holds no pixels and touches no DOM, so every rule about keys and dragging is tested directly.
 */
export class CaptureSession {
  tool: Tool = 'region'
  region: Rect | null = null
  hover: Rect | null = null
  marks: readonly Mark[] = []
  /** The mark being drawn. It joins `marks` when the button is let go. */
  draft: Mark | null = null
  selectedId: number | null = null
  style: Style
  keepRegion: boolean
  pointer: Point
  /** Where text is being typed; the view shows a text field there. */
  typingAt: Point | null = null
  /** The text being changed, when typing started on one that exists. */
  typingOver: (Mark & { kind: 'text' }) | null = null
  outcome: Outcome | null = null

  private drag: Drag | null = null
  private undoStack: (readonly Mark[])[] = []
  private redoStack: (readonly Mark[])[] = []
  private nextId = 1
  private beforeEyedropper: Tool = 'region'
  private styleGroup: string | null = null
  readonly setup: Setup

  constructor(setup: Setup) {
    this.setup = setup
    this.pointer = setup.pointer
    this.style = setup.style ?? DEFAULT_STYLE
    this.keepRegion = setup.keepRegion
    this.updateHover()
  }

  get dragging(): boolean { return this.drag !== null }
  get drawingRegion(): boolean { return this.drag?.kind === 'newRegion' }
  get turning(): boolean { return this.drag?.kind === 'turnMark' }
  get selected(): Mark | undefined { return this.marks.find(m => m.id === this.selectedId) }
  /** The kind whose options to show: the selected mark's, otherwise the active tool's. */
  get styledKind(): MarkKind | null {
    const tool = this.tool === 'eyedropper' ? this.beforeEyedropper : this.tool
    return this.selected?.kind ?? (tool === 'region' || tool === 'select' || tool === 'eyedropper' ? null : tool)
  }
  get shownStyle(): Style { return this.selected?.style ?? this.style }
  get canBringBack(): boolean { return this.marks.length === 0 && !!this.setup.previous?.length }
  get activeMonitor(): Rect { return this.setup.monitors.find(m => contains(m, this.pointer)) ?? this.setup.desktop }

  // Pointer

  /** Ctrl draws a new mark even on top of the one just drawn. */
  press(p: Point, mods: Mods = {}): void {
    if (this.outcome || this.drag) return
    this.pointer = p
    if (this.tool === 'region') return this.pressRegion(p)
    if (this.tool === 'select') return this.pressSelect(p)
    // The view reads the colour from the picture; there are no pixels here.
    if (this.tool === 'eyedropper') return
    // The mark just drawn is still selected, so it can be adjusted before drawing the next one elsewhere.
    if (!mods.ctrl && (this.pressHandle(p) || this.pressSelected(p))) return
    this.selectedId = null
    const base = { id: this.nextId++, style: this.style }
    switch (this.tool) {
      case 'text': this.typingAt = p; return
      case 'step': this.commit([...this.marks, { ...base, kind: 'step', at: p }]); this.selectedId = base.id; return
      case 'arrow': case 'line': this.draft = { ...base, kind: this.tool, from: p, to: p }; break
      case 'pen': case 'highlight': this.draft = { ...base, kind: this.tool, points: [p] }; break
      default: this.draft = { ...base, kind: this.tool, rect: { ...p, width: 0, height: 0 }, angle: 0 }
    }
    this.drag = { kind: 'draw', start: p }
  }

  move(p: Point, mods: Mods = {}): void {
    if (this.outcome) return
    this.pointer = p
    const d = this.drag, desktop = this.setup.desktop
    switch (d?.kind) {
      case undefined: this.updateHover(); return
      case 'newRegion':
        if (mods.ctrl && this.region) {
          // Ctrl carries the region along instead of resizing it; the start corner goes with it.
          const next = moveWithin(this.region, p.x - d.last.x, p.y - d.last.y, desktop)
          d.start = { x: d.start.x + next.x - this.region.x, y: d.start.y + next.y - this.region.y }
          this.region = next
        } else {
          this.region = clip(rectFrom(d.start, mods.shift ? this.squareInside(d.start, p) : p), desktop)
        }
        d.last = p
        return
      case 'moveRegion':
        this.region = moveWithin(this.region!, p.x - d.last.x, p.y - d.last.y, desktop)
        d.last = p
        return
      case 'sizeRegion':
        this.region = clip(resizeRect(d.from, d.handle, this.carried(handlePoints(d.from)[d.handle], d.start, p)), desktop) ?? this.region
        return
      case 'draw': this.draft = this.drawn(this.draft!, d.start, p, mods); return
      case 'moveMark': this.replace(moved(d.from, p.x - d.start.x, p.y - d.start.y)); return
      case 'turnMark': {
        const about = centre(bounds(d.from))
        this.replace(turnedTo(d.from, angleOf(d.from) + angleTo(about, p) - angleTo(about, d.start), !!mods.shift))
        return
      }
      case 'sizeMark': this.replace(resized(d.from, d.handle, this.carried(this.handlePoint(d.from, d.handle), d.start, p))); return
    }
  }

  release(p: Point, mods: Mods = {}): void {
    const d = this.drag
    if (this.outcome || !d) return
    this.move(p, mods)
    this.drag = null
    switch (d.kind) {
      case 'newRegion':
        if (!this.region || (this.region.width < CLICK && this.region.height < CLICK)) {
          this.region = this.windowAt(p)
        }
        this.hover = null
        if (this.region && !this.keepRegion && !mods.alt) this.finish('finish')
        else this.updateHover()
        return
      case 'draw': {
        const mark = this.draft!
        this.draft = null
        const size = bounds(mark)
        if (Math.max(size.width, size.height) >= CLICK) { this.commit([...this.marks, mark]); this.selectedId = mark.id }
        return
      }
      case 'moveMark': case 'sizeMark': case 'turnMark': {
        // The drag changed the mark live; undo has to go back to how it was before.
        const now = this.marks
        const before = now.map(m => m.id === d.from.id ? d.from : m)
        if (distance(p, d.start) > 0) {
          this.marks = before
          this.commit(now)
        }
      }
    }
  }

  /** Right-click removes the mark under it, then an open region, and otherwise cancels. */
  secondary(p: Point): void {
    if (this.outcome) return
    if (this.drag) return this.abandonDrag()
    const mark = markAt(this.marks, p, GRAB)
    if (mark) this.remove(mark.id)
    else if (this.region) this.clearRegion()
    else this.cancel()
  }

  // Keys

  /** Returns true when the key meant something here. */
  key(key: string, mods: Mods = {}): boolean {
    if (this.outcome || this.typingAt) return false
    const k = key.length === 1 ? key.toLowerCase() : key
    if (mods.ctrl) {
      // Word's keys are Ctrl+Shift+> and Ctrl+Shift+<. They work without Shift too.
      if (k === '>' || k === '.') return this.resizeText(1)
      if (k === '<' || k === ',') return this.resizeText(-1)
      switch (k) {
        case 'z': if (mods.shift) this.redo(); else this.undo(); return true
        case 'y': this.redo(); return true
        case 'c': return this.finish('copy')
        case 's': return this.finish('save')
        case 'p': return this.finish('pin')
      }
      return false
    }
    if (mods.alt) return false
    const step = mods.shift ? 10 : 1
    switch (k) {
      case 'Escape': this.escape(); return true
      case 'Enter': return this.finish('finish')
      case 'Tab': this.setTool('region'); return true
      case ' ': this.region = this.setup.desktop; return this.finish('finish')
      case '`': this.region = this.activeMonitor; return this.finish('finish')
      case 'Delete': case 'Backspace':
        if (this.selectedId !== null) this.remove(this.selectedId)
        else if (this.region) this.clearRegion()
        return true
      case 'ArrowLeft': return this.nudge(-step, 0)
      case 'ArrowRight': return this.nudge(step, 0)
      case 'ArrowUp': return this.nudge(0, -step)
      case 'ArrowDown': return this.nudge(0, step)
    }
    if (k === '[' || k === ']') return this.resizeStyle(k === ']' ? 1 : -1)
    if (k === 'g') { this.bringBack(); return true }
    const tool = TOOL_KEYS[k]
    if (!tool) return false
    this.setTool(tool)
    return true
  }

  setTool(tool: Tool): void {
    if (this.drag) this.abandonDrag()
    if (tool === 'eyedropper') { if (this.tool !== 'eyedropper') this.beforeEyedropper = this.tool }
    else if (tool !== 'select') this.selectedId = null
    this.tool = tool
    this.updateHover()
  }

  /**
   * Sets the style for the next mark, and for the selected one. Changes that share a `group`, such as one drag of a
   * slider, undo together.
   */
  setStyle(change: Partial<Style>, group: string | null = null): void {
    this.style = { ...this.style, ...change }
    const m = this.selected
    if (!m || this.drag) return
    const style = { ...m.style, ...change }
    if (JSON.stringify(style) === JSON.stringify(m.style)) return
    const next: Mark = m.kind === 'text' ? reworded(m, m.text, style, this.setup.measure(m.text, style)) : { ...m, style }
    if (group !== null && group === this.styleGroup) return this.replace(next)
    this.commit(this.marks.map(x => x.id === m.id ? next : x))
    this.styleGroup = group
  }

  /** Ends typing. Clearing an existing text removes it. */
  finishText(text: string): void {
    const at = this.typingAt, id = this.typingOver?.id
    // Its style may have changed while typing, so take the mark as it is now.
    const now = this.marks.find(m => m.id === id), over = now?.kind === 'text' ? now : null
    this.typingAt = this.typingOver = null
    if (!at) return
    const empty = !text.trim()
    if (over) {
      if (empty) this.remove(over.id)
      else if (text !== over.text) {
        this.commit(this.marks.map(m => m.id === over.id ? reworded(over, text, over.style, this.setup.measure(text, over.style)) : m))
      }
    } else if (!empty) {
      const id = this.nextId++
      this.commit([...this.marks, { id, kind: 'text', at, text, style: this.style, box: this.setup.measure(text, this.style), angle: 0 }])
      this.selectedId = id
    }
  }

  /** One of Word's steps up or down, for the text being typed, the selected text or the next one. */
  resizeText(direction: 1 | -1): boolean {
    if (this.styledKind !== 'text') return false
    this.setStyle({ textSize: nextTextSize(this.shownStyle.textSize, direction) })
    return true
  }

  private resizeStyle(direction: 1 | -1): boolean {
    const option = this.styledKind && sizeOption(this.styledKind)
    if (!option) return false
    const now = this.shownStyle[option]
    this.setStyle({ [option]: clampOption(option, now + direction * (option === 'textSize' ? 2 : 1)) })
    return true
  }

  /** Opens a text again, as double-clicking it does. */
  editText(p: Point): boolean {
    const m = markAt(this.marks, p, GRAB)
    if (m?.kind !== 'text' || (this.tool !== 'select' && m.id !== this.selectedId)) return false
    this.drag = null
    this.selectedId = m.id
    this.typingAt = m.at
    this.typingOver = m
    return true
  }

  /** Ends the eyedropper and goes back to the tool before it. */
  leaveEyedropper(): void {
    if (this.tool === 'eyedropper') { this.tool = this.beforeEyedropper; this.updateHover() }
  }

  /** Puts the last capture's marks on this one, as one step that can be undone. */
  bringBack(): void {
    if (this.canBringBack) this.commit(this.setup.previous!.map(m => ({ ...m, id: this.nextId++ })))
  }

  snapshot(): Snapshot {
    return { marks: this.marks, undo: [...this.undoStack], redo: [...this.redoStack], region: this.region }
  }

  /** Carries on from a finished capture. `edit` keeps its region; `reselect` asks for a new one. */
  resume(from: Snapshot, mode: 'edit' | 'reselect'): void {
    this.marks = from.marks
    this.undoStack = [...from.undo]
    this.redoStack = [...from.redo]
    this.nextId = 1 + [from.marks, ...from.undo, ...from.redo].flat().reduce((top, m) => Math.max(top, m.id), 0)
    this.region = mode === 'edit' ? from.region : null
    this.setTool(mode === 'edit' ? 'select' : 'region')
  }

  undo(): void { this.step(this.undoStack, this.redoStack) }
  redo(): void { this.step(this.redoStack, this.undoStack) }
  get canUndo(): boolean { return this.undoStack.length > 0 }
  get canRedo(): boolean { return this.redoStack.length > 0 }

  finish(action: Action): boolean {
    if (!this.region || this.outcome) return false
    this.outcome = { kind: 'done', action, region: this.region }
    return true
  }

  cancel(): void { this.outcome = { kind: 'cancelled' } }

  /** What a press at the pointer would do, for the cursor. */
  handleAt(p: Point): RegionHandle | MarkHandle | 'move' | null {
    if (this.tool === 'region' && this.region) return this.regionHandle(p) ?? (contains(this.region, p) ? 'move' : null)
    if (this.tool === 'region' || this.tool === 'eyedropper') return null
    const m = this.selected
    const handle = m && markHandles(m).find(([, q]) => distance(p, q) <= GRAB)?.[0]
    if (handle) return handle
    return (this.tool === 'select' ? markAt(this.marks, p, GRAB) : m && grips(m, p, GRAB)) ? 'move' : null
  }

  // Inside

  private pressRegion(p: Point): void {
    if (this.region) {
      const handle = this.regionHandle(p)
      if (handle) { this.drag = { kind: 'sizeRegion', handle, start: p, from: this.region }; return }
      if (contains(this.region, p)) { this.drag = { kind: 'moveRegion', last: p }; return }
    }
    this.region = null
    this.drag = { kind: 'newRegion', start: p, last: p }
  }

  private pressSelect(p: Point): void {
    if (this.pressHandle(p)) return
    const mark = markAt(this.marks, p, GRAB)
    this.selectedId = mark?.id ?? null
    if (mark) this.drag = { kind: 'moveMark', start: p, from: mark }
  }

  private pressHandle(p: Point): boolean {
    const from = this.selected
    const handle = from && markHandles(from).find(([, q]) => distance(p, q) <= GRAB)?.[0]
    if (!from || !handle) return false
    this.drag = handle === 'turn' ? { kind: 'turnMark', start: p, from } : { kind: 'sizeMark', handle, start: p, from }
    return true
  }

  private pressSelected(p: Point): boolean {
    const from = this.selected
    if (!from || !grips(from, p, GRAB)) return false
    this.drag = { kind: 'moveMark', start: p, from }
    return true
  }

  private drawn(m: Mark, start: Point, p: Point, mods: Mods): Mark {
    switch (m.kind) {
      case 'arrow': case 'line': return { ...m, to: mods.shift ? snapAngle(start, p) : p }
      case 'pen': case 'highlight':
        return mods.shift ? { ...m, points: [start, snapAngle(start, p)] } : { ...m, points: [...m.points, p] }
      case 'text': case 'step': return m
      default: return { ...m, rect: rectFrom(start, mods.shift ? squareCorner(start, p) : p) }
    }
  }

  /** The square's far corner, held inside the desktop so clipping can't make it a rectangle. */
  private squareInside(a: Point, b: Point): Point {
    const d = this.setup.desktop, c = squareCorner(a, b)
    const room = Math.min(c.x < a.x ? a.x - d.x : d.x + d.width - a.x, c.y < a.y ? a.y - d.y : d.y + d.height - a.y)
    const side = Math.min(Math.abs(c.x - a.x), room)
    return { x: a.x + (c.x < a.x ? -side : side), y: a.y + (c.y < a.y ? -side : side) }
  }

  private regionHandle(p: Point): RegionHandle | null {
    if (!this.region) return null
    const all = Object.entries(handlePoints(this.region)) as [RegionHandle, Point][]
    return all.find(([, q]) => distance(p, q) <= GRAB)?.[0] ?? null
  }

  /** Keeps a handle's offset from the pointer, so grabbing it off centre doesn't make it jump. */
  private carried(handle: Point, start: Point, p: Point): Point {
    return { x: handle.x + p.x - start.x, y: handle.y + p.y - start.y }
  }

  private handlePoint(m: Mark, handle: MarkHandle): Point {
    return markHandles(m).find(([h]) => h === handle)![1]
  }

  private windowAt(p: Point): Rect | null {
    const w = this.setup.windows.find(r => contains(r, p))
    return w ? clip(w, this.setup.desktop) : null
  }

  private updateHover(): void {
    this.hover = this.tool === 'region' && !this.region ? this.windowAt(this.pointer) : null
  }

  private clearRegion(): void { this.region = null; this.updateHover() }

  private escape(): void {
    if (this.drag) this.abandonDrag()
    else if (this.tool === 'eyedropper') this.leaveEyedropper()
    else if (this.selectedId !== null) this.selectedId = null
    else if (this.region) this.clearRegion()
    else this.cancel()
  }

  private abandonDrag(): void {
    const d = this.drag
    this.drag = null
    this.draft = null
    if (d?.kind === 'newRegion') this.region = null
    if (d?.kind === 'sizeRegion') this.region = d.from
    if (d?.kind === 'moveMark' || d?.kind === 'sizeMark' || d?.kind === 'turnMark') this.replace(d.from)
    this.updateHover()
  }

  private nudge(dx: number, dy: number): boolean {
    const m = this.selected
    if (m) this.commit(this.marks.map(x => x.id === m.id ? moved(m, dx, dy) : x))
    else if (this.region) this.region = moveWithin(this.region, dx, dy, this.setup.desktop)
    else return false
    return true
  }

  private remove(id: number): void {
    this.commit(this.marks.filter(m => m.id !== id))
    if (this.selectedId === id) this.selectedId = null
  }

  private replace(m: Mark): void { this.marks = this.marks.map(x => x.id === m.id ? m : x) }

  private commit(marks: readonly Mark[]): void {
    this.styleGroup = null
    this.undoStack.push(this.marks)
    this.redoStack = []
    this.marks = marks
  }

  private step(from: (readonly Mark[])[], to: (readonly Mark[])[]): void {
    const marks = from.pop()
    if (!marks || this.drag) { if (marks) from.push(marks); return }
    this.styleGroup = null
    to.push(this.marks)
    this.marks = marks
    if (!this.selected) this.selectedId = null
  }
}
