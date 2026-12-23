import {
  type Point, type Rect, type RegionHandle,
  clip, contains, distance, handlePoints, moveWithin, rectFrom, resizeRect, snapAngle, squareCorner,
} from './geometry.ts'
import { type Mark, type MarkHandle, type MarkKind, bounds, markAt, markHandles, moved, resized, textSize } from './marks.ts'

export type Tool = 'region' | 'select' | MarkKind
/** `finish` lets the pressed shortcut decide what happens; the others were asked for by key or button. */
export type Action = 'finish' | 'copy' | 'save' | 'edit'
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
}

export const TOOL_KEYS: Record<string, Tool> = {
  v: 'select', r: 'rectangle', o: 'ellipse', e: 'ellipse', a: 'arrow', l: 'line', f: 'pen', t: 'text',
  n: 'step', h: 'highlight', x: 'redact', b: 'blur', p: 'pixelate',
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
  colour = '#e63333'
  width = 4
  pointer: Point
  /** Where text is being typed; the view shows a text field there. */
  typingAt: Point | null = null
  outcome: Outcome | null = null

  private drag: Drag | null = null
  private undoStack: (readonly Mark[])[] = []
  private redoStack: (readonly Mark[])[] = []
  private nextId = 1
  readonly setup: Setup

  constructor(setup: Setup) {
    this.setup = setup
    this.pointer = setup.pointer
    this.updateHover()
  }

  get dragging(): boolean { return this.drag !== null }
  get drawingRegion(): boolean { return this.drag?.kind === 'newRegion' }
  get selected(): Mark | undefined { return this.marks.find(m => m.id === this.selectedId) }
  get activeMonitor(): Rect { return this.setup.monitors.find(m => contains(m, this.pointer)) ?? this.setup.desktop }

  // Pointer

  press(p: Point): void {
    if (this.outcome || this.drag) return
    this.pointer = p
    if (this.tool === 'region') return this.pressRegion(p)
    if (this.tool === 'select') return this.pressSelect(p)
    this.selectedId = null
    const base = { id: this.nextId++, colour: this.colour, width: this.width }
    switch (this.tool) {
      case 'text': this.typingAt = p; return
      case 'step': this.commit([...this.marks, { ...base, kind: 'step', at: p }]); return
      case 'arrow': case 'line': this.draft = { ...base, kind: this.tool, from: p, to: p }; break
      case 'pen': case 'highlight': this.draft = { ...base, kind: this.tool, points: [p] }; break
      default: this.draft = { ...base, kind: this.tool, rect: { ...p, width: 0, height: 0 } }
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
        if (this.region && !this.setup.keepRegion && !mods.alt) this.finish('finish')
        else this.updateHover()
        return
      case 'draw': {
        const mark = this.draft!
        this.draft = null
        const size = bounds(mark)
        if (Math.max(size.width, size.height) >= CLICK) this.commit([...this.marks, mark])
        return
      }
      case 'moveMark': case 'sizeMark': {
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
      switch (k) {
        case 'z': if (mods.shift) this.redo(); else this.undo(); return true
        case 'y': this.redo(); return true
        case 'c': return this.finish('copy')
        case 's': return this.finish('save')
        case 'e': return this.finish('edit')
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
    const tool = TOOL_KEYS[k]
    if (!tool) return false
    this.setTool(tool)
    return true
  }

  setTool(tool: Tool): void {
    if (this.drag) this.abandonDrag()
    this.tool = tool
    if (tool !== 'select') this.selectedId = null
    this.updateHover()
  }

  /** Sets the style for the next mark, and for the selected one. */
  setStyle(style: { colour?: string; width?: number }): void {
    this.colour = style.colour ?? this.colour
    this.width = style.width ?? this.width
    const m = this.selected
    if (!m) return
    const next = { ...m, colour: style.colour ?? m.colour, width: style.width ?? m.width }
    if (next.colour === m.colour && next.width === m.width) return
    this.commit(this.marks.map(x => x.id === m.id ? next : x))
  }

  /** Ends typing. `box` is the measured size of the text. */
  finishText(text: string, box: { width: number; height: number }): void {
    const at = this.typingAt
    this.typingAt = null
    if (!at || !text.trim()) return
    this.commit([...this.marks, {
      id: this.nextId++, kind: 'text', at, text, box, size: textSize(this.width), colour: this.colour, width: this.width,
    }])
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
    if (this.tool !== 'select') return null
    const m = this.selected
    const handle = m && markHandles(m).find(([, q]) => distance(p, q) <= GRAB)?.[0]
    return handle ?? (markAt(this.marks, p, GRAB) ? 'move' : null)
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
    const current = this.selected
    const handle = current && markHandles(current).find(([, q]) => distance(p, q) <= GRAB)?.[0]
    if (current && handle) { this.drag = { kind: 'sizeMark', handle, start: p, from: current }; return }
    const mark = markAt(this.marks, p, GRAB)
    this.selectedId = mark?.id ?? null
    if (mark) this.drag = { kind: 'moveMark', start: p, from: mark }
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
    if (d?.kind === 'moveMark' || d?.kind === 'sizeMark') this.replace(d.from)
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
    this.undoStack.push(this.marks)
    this.redoStack = []
    this.marks = marks
  }

  private step(from: (readonly Mark[])[], to: (readonly Mark[])[]): void {
    const marks = from.pop()
    if (!marks || this.drag) { if (marks) from.push(marks); return }
    to.push(this.marks)
    this.marks = marks
    if (!this.selected) this.selectedId = null
  }
}
