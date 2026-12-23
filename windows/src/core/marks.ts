import { type Point, type Rect, type Corner, centre, contains, distance, distanceToSegment, handlePoints, rectFrom, turned } from './geometry.ts'
import type { Style } from './style.ts'

export type BoxKind = 'rectangle' | 'ellipse' | 'redact' | 'blur' | 'pixelate'
export type LineKind = 'arrow' | 'line'
export type PathKind = 'pen' | 'highlight'
export type MarkKind = BoxKind | LineKind | PathKind | 'text' | 'step'

interface Common { id: number; style: Style }
export type Mark =
  | Common & { kind: BoxKind; rect: Rect; angle: number }
  | Common & { kind: LineKind; from: Point; to: Point }
  | Common & { kind: PathKind; points: Point[] }
  | Common & { kind: 'text'; at: Point; text: string; box: Size; angle: number }
  | Common & { kind: 'step'; at: Point }

export interface Size { width: number; height: number }
export type MarkHandle = Corner | 'from' | 'to' | 'turn'

export const highlightWidth = (width: number): number => width * 2.5 + 8
export const stepRadius = (width: number): number => 12 + width * 2
/** Space round text that has a fill or a border. */
export const textPadding = (s: Style): number => s.textFill || s.textBorder ? Math.round(s.textSize * 0.35) : 0

/** Where the mark is before it is turned. */
export function bounds(m: Mark): Rect {
  switch (m.kind) {
    case 'arrow': case 'line': return rectFrom(m.from, m.to)
    case 'pen': case 'highlight': {
      const xs = m.points.map(p => p.x), ys = m.points.map(p => p.y)
      const x = xs.reduce((a, b) => Math.min(a, b)), y = ys.reduce((a, b) => Math.min(a, b))
      return { x, y, width: xs.reduce((a, b) => Math.max(a, b)) - x, height: ys.reduce((a, b) => Math.max(a, b)) - y }
    }
    case 'text': {
      const pad = textPadding(m.style)
      return { x: m.at.x - pad, y: m.at.y - pad, width: m.box.width + pad * 2, height: m.box.height + pad * 2 }
    }
    case 'step': {
      const r = stepRadius(m.style.width)
      return { x: m.at.x - r, y: m.at.y - r, width: r * 2, height: r * 2 }
    }
    default: return m.rect
  }
}

export const angleOf = (m: Mark): number => 'angle' in m ? m.angle : 0

/** The mark's corners as they are on screen, clockwise from its own top left. */
export function corners(m: Mark): [Point, Point, Point, Point] {
  const r = bounds(m), h = handlePoints(r), at = (p: Point): Point => turned(p, centre(r), angleOf(m))
  return [at(h.nw), at(h.ne), at(h.se), at(h.sw)]
}

/** The upright box round the mark once turned. */
export function extent(m: Mark): Rect {
  const c = corners(m), xs = c.map(p => p.x), ys = c.map(p => p.y)
  return rectFrom({ x: Math.min(...xs), y: Math.min(...ys) }, { x: Math.max(...xs), y: Math.max(...ys) })
}

/** Whether a press at `p` picks this mark up. Outlined shapes count inside as well as on the line. */
export function hits(m: Mark, p: Point, tolerance: number): boolean {
  switch (m.kind) {
    case 'arrow': case 'line': return distanceToSegment(p, m.from, m.to) <= tolerance + m.style.width / 2
    case 'pen': case 'highlight': {
      const reach = tolerance + (m.kind === 'pen' ? m.style.width : highlightWidth(m.style.width)) / 2
      return m.points.some((q, i) => distanceToSegment(p, m.points[Math.max(0, i - 1)]!, q) <= reach)
    }
    case 'step': return distance(p, m.at) <= stepRadius(m.style.width) + tolerance
    default: {
      const r = bounds(m)
      return contains(grown(r, tolerance), turned(p, centre(r), -angleOf(m)))
    }
  }
}

const grown = (r: Rect, by: number): Rect => ({ x: r.x - by, y: r.y - by, width: r.width + by * 2, height: r.height + by * 2 })

/**
 * Whether a press moves the mark just drawn while its tool is still active, instead of drawing the next one. An outline
 * is held by its edge, so there is room to draw inside it. Pen strokes never are: handwriting puts them close together.
 */
export function grips(m: Mark, p: Point, tolerance: number): boolean {
  if (m.kind === 'pen' || m.kind === 'highlight' || !hits(m, p, tolerance)) return false
  if ((m.kind !== 'rectangle' && m.kind !== 'ellipse') || m.style.shape !== 'outline') return true
  const r = bounds(m), c = centre(r), q = turned(p, c, -m.angle), reach = tolerance + m.style.width / 2
  if (m.kind === 'rectangle') return !contains(grown(r, -reach), q) || Math.min(r.width, r.height) <= reach * 2
  const inside = { x: r.width / 2 - reach, y: r.height / 2 - reach }
  return inside.x <= 0 || inside.y <= 0 || ((q.x - c.x) / inside.x) ** 2 + ((q.y - c.y) / inside.y) ** 2 >= 1
}

export const markAt = (marks: readonly Mark[], p: Point, tolerance: number): Mark | undefined =>
  marks.findLast(m => hits(m, p, tolerance))

export function moved(m: Mark, dx: number, dy: number): Mark {
  const shift = (p: Point): Point => ({ x: p.x + dx, y: p.y + dy })
  switch (m.kind) {
    case 'arrow': case 'line': return { ...m, from: shift(m.from), to: shift(m.to) }
    case 'pen': case 'highlight': return { ...m, points: m.points.map(shift) }
    case 'text': case 'step': return { ...m, at: shift(m.at) }
    default: return { ...m, rect: { ...m.rect, ...shift(m.rect) } }
  }
}

const TURN_GAP = 28

/** The handle that turns a mark: above it, or below when that would be off the top of the desktop. */
function turnHandle(m: Mark): Point {
  const r = bounds(m), c = centre(r), above = turned({ x: c.x, y: r.y - TURN_GAP }, c, angleOf(m))
  return above.y >= 8 ? above : turned({ x: c.x, y: r.y + r.height + TURN_GAP }, c, angleOf(m))
}

/** Lines are repointed by their ends, boxes by their corners. Boxes and text can be turned. */
export function markHandles(m: Mark): [MarkHandle, Point][] {
  switch (m.kind) {
    case 'arrow': case 'line': return [['from', m.from], ['to', m.to]]
    case 'pen': case 'highlight': case 'step': return []
    case 'text': return [['turn', turnHandle(m)]]
    default: {
      const [nw, ne, se, sw] = corners(m)
      return [['nw', nw], ['ne', ne], ['se', se], ['sw', sw], ['turn', turnHandle(m)]]
    }
  }
}

export function resized(m: Mark, handle: MarkHandle, p: Point): Mark {
  if (m.kind === 'arrow' || m.kind === 'line') return handle === 'from' ? { ...m, from: p } : { ...m, to: p }
  if (!('rect' in m) || handle === 'from' || handle === 'to' || handle === 'turn') return m
  // The opposite corner stays where it is on screen, whatever the angle.
  const all = corners(m), fixed = all[{ nw: 2, ne: 3, se: 0, sw: 1 }[handle]]!
  const middle = { x: (fixed.x + p.x) / 2, y: (fixed.y + p.y) / 2 }
  return { ...m, rect: rectFrom(turned(fixed, middle, -m.angle), turned(p, middle, -m.angle)) }
}

const QUARTER = Math.PI / 2, NEAR = Math.PI / 60

/** The mark turned to an angle, settling on level when it is close, or on 15 degree steps with `steps`. */
export function turnedTo(m: Mark, angle: number, steps: boolean): Mark {
  if (!('angle' in m)) return m
  const quarter = Math.round(angle / QUARTER) * QUARTER
  const settled = steps ? Math.round(angle / (Math.PI / 12)) * (Math.PI / 12) : Math.abs(angle - quarter) < NEAR ? quarter : angle
  const full = Math.PI * 2
  return { ...m, angle: ((settled % full) + full) % full }
}

/** The text with new words or style. Its top left corner stays put on screen, even when it is turned. */
export function reworded(m: Mark & { kind: 'text' }, text: string, style: Style, box: Size): Mark {
  const corner = turned(m.at, { x: m.at.x + m.box.width / 2, y: m.at.y + m.box.height / 2 }, m.angle)
  const half = turned({ x: box.width / 2, y: box.height / 2 }, { x: 0, y: 0 }, m.angle)
  return { ...m, text, style, box, at: { x: corner.x + half.x - box.width / 2, y: corner.y + half.y - box.height / 2 } }
}

/** Steps are numbered by the order they were placed, so deleting one closes the gap. */
export function stepNumber(marks: readonly Mark[], id: number): number {
  return marks.filter(m => m.kind === 'step').findIndex(m => m.id === id) + 1
}

/** A, B … Z, AA, AB and so on, or the number itself. */
export function stepLabel(n: number, labels: Style['stepLabels']): string {
  if (labels === 'numbers') return String(n)
  let out = ''
  for (let left = n; left > 0; left = Math.floor((left - 1) / 26)) out = String.fromCharCode(65 + (left - 1) % 26) + out
  return out
}
