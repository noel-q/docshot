import { type Point, type Rect, type Corner, contains, distance, distanceToSegment, handlePoints, rectFrom, resizeRect } from './geometry.ts'

export type BoxKind = 'rectangle' | 'ellipse' | 'redact' | 'blur' | 'pixelate'
export type LineKind = 'arrow' | 'line'
export type PathKind = 'pen' | 'highlight'
export type MarkKind = BoxKind | LineKind | PathKind | 'text' | 'step'

interface Common { id: number; colour: string; width: number }
export type Mark =
  | Common & { kind: BoxKind; rect: Rect }
  | Common & { kind: LineKind; from: Point; to: Point }
  | Common & { kind: PathKind; points: Point[] }
  | Common & { kind: 'text'; at: Point; text: string; size: number; box: { width: number; height: number } }
  | Common & { kind: 'step'; at: Point }

export type MarkHandle = Corner | 'from' | 'to'

export const highlightWidth = (width: number): number => width * 2.5 + 8
export const stepRadius = (width: number): number => 12 + width * 2
export const textSize = (width: number): number => 14 + width * 3

export function bounds(m: Mark): Rect {
  switch (m.kind) {
    case 'arrow': case 'line': return rectFrom(m.from, m.to)
    case 'pen': case 'highlight': {
      const xs = m.points.map(p => p.x), ys = m.points.map(p => p.y)
      const x = xs.reduce((a, b) => Math.min(a, b)), y = ys.reduce((a, b) => Math.min(a, b))
      return { x, y, width: xs.reduce((a, b) => Math.max(a, b)) - x, height: ys.reduce((a, b) => Math.max(a, b)) - y }
    }
    case 'text': return { ...m.at, ...m.box }
    case 'step': {
      const r = stepRadius(m.width)
      return { x: m.at.x - r, y: m.at.y - r, width: r * 2, height: r * 2 }
    }
    default: return m.rect
  }
}

/** Whether a press at `p` picks this mark up. Outlined shapes count inside as well as on the line. */
export function hits(m: Mark, p: Point, tolerance: number): boolean {
  switch (m.kind) {
    case 'arrow': case 'line': return distanceToSegment(p, m.from, m.to) <= tolerance + m.width / 2
    case 'pen': case 'highlight': {
      const reach = tolerance + (m.kind === 'pen' ? m.width : highlightWidth(m.width)) / 2
      return m.points.some((q, i) => distanceToSegment(p, m.points[Math.max(0, i - 1)]!, q) <= reach)
    }
    case 'step': return distance(p, m.at) <= stepRadius(m.width) + tolerance
    default: {
      const r = bounds(m)
      return contains({ x: r.x - tolerance, y: r.y - tolerance, width: r.width + tolerance * 2, height: r.height + tolerance * 2 }, p)
    }
  }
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

/** Lines are repointed by their ends, boxes by their corners. Other marks only move. */
export function markHandles(m: Mark): [MarkHandle, Point][] {
  switch (m.kind) {
    case 'arrow': case 'line': return [['from', m.from], ['to', m.to]]
    case 'pen': case 'highlight': case 'text': case 'step': return []
    default: {
      const h = handlePoints(m.rect)
      return [['nw', h.nw], ['ne', h.ne], ['se', h.se], ['sw', h.sw]]
    }
  }
}

export function resized(m: Mark, handle: MarkHandle, p: Point): Mark {
  if (m.kind === 'arrow' || m.kind === 'line') return handle === 'from' ? { ...m, from: p } : { ...m, to: p }
  if ('rect' in m && handle !== 'from' && handle !== 'to') return { ...m, rect: resizeRect(m.rect, handle, p) }
  return m
}

/** Steps are numbered by the order they were placed, so deleting one closes the gap. */
export function stepNumber(marks: readonly Mark[], id: number): number {
  return marks.filter(m => m.kind === 'step').findIndex(m => m.id === id) + 1
}
