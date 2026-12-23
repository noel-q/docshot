/** All geometry is in physical pixels of the frozen desktop picture, origin top left. */
export interface Point { x: number; y: number }
export interface Rect { x: number; y: number; width: number; height: number }

export type Corner = 'nw' | 'ne' | 'se' | 'sw'
export type Edge = 'n' | 'e' | 's' | 'w'
export type RegionHandle = Corner | Edge

export const contains = (r: Rect, p: Point): boolean =>
  p.x >= r.x && p.y >= r.y && p.x < r.x + r.width && p.y < r.y + r.height

export const centre = (r: Rect): Point => ({ x: r.x + r.width / 2, y: r.y + r.height / 2 })

export const distance = (a: Point, b: Point): number => Math.hypot(a.x - b.x, a.y - b.y)

export function rectFrom(a: Point, b: Point): Rect {
  const x = Math.min(a.x, b.x), y = Math.min(a.y, b.y)
  return { x, y, width: Math.max(a.x, b.x) - x, height: Math.max(a.y, b.y) - y }
}

/** The far corner that makes the shape from `a` to `b` a square, growing towards `b`. */
export function squareCorner(a: Point, b: Point): Point {
  const side = Math.max(Math.abs(b.x - a.x), Math.abs(b.y - a.y))
  return { x: a.x + (b.x < a.x ? -side : side), y: a.y + (b.y < a.y ? -side : side) }
}

/** `b` turned round `a` to the nearest 45 degrees. */
export function snapAngle(a: Point, b: Point): Point {
  const step = Math.PI / 4
  const angle = Math.round(Math.atan2(b.y - a.y, b.x - a.x) / step) * step
  const length = distance(a, b)
  return { x: a.x + length * Math.cos(angle), y: a.y + length * Math.sin(angle) }
}

/** Whole pixels, cut to `bounds`. Null when nothing is left. */
export function clip(r: Rect, bounds: Rect): Rect | null {
  const x = Math.max(Math.round(r.x), bounds.x), y = Math.max(Math.round(r.y), bounds.y)
  const right = Math.min(Math.round(r.x + r.width), bounds.x + bounds.width)
  const bottom = Math.min(Math.round(r.y + r.height), bounds.y + bounds.height)
  return right > x && bottom > y ? { x, y, width: right - x, height: bottom - y } : null
}

/** Moves a rect without changing its size, stopping at the edges of `bounds`. */
export function moveWithin(r: Rect, dx: number, dy: number, bounds: Rect): Rect {
  return {
    ...r,
    x: Math.max(bounds.x, Math.min(r.x + dx, bounds.x + bounds.width - r.width)),
    y: Math.max(bounds.y, Math.min(r.y + dy, bounds.y + bounds.height - r.height)),
  }
}

export function handlePoints(r: Rect): Record<RegionHandle, Point> {
  const right = r.x + r.width, bottom = r.y + r.height, mid = centre(r)
  return {
    nw: { x: r.x, y: r.y }, ne: { x: right, y: r.y }, se: { x: right, y: bottom }, sw: { x: r.x, y: bottom },
    n: { x: mid.x, y: r.y }, e: { x: right, y: mid.y }, s: { x: mid.x, y: bottom }, w: { x: r.x, y: mid.y },
  }
}

/** The rect with one handle dragged to `p`. Dragging past the far side flips it. */
export function resizeRect(r: Rect, handle: RegionHandle, p: Point): Rect {
  const a = { x: r.x, y: r.y }, b = { x: r.x + r.width, y: r.y + r.height }
  if (handle.includes('w')) a.x = p.x
  if (handle.includes('e')) b.x = p.x
  if (handle.includes('n')) a.y = p.y
  if (handle.includes('s')) b.y = p.y
  return rectFrom(a, b)
}

export function distanceToSegment(p: Point, a: Point, b: Point): number {
  const dx = b.x - a.x, dy = b.y - a.y, length = dx * dx + dy * dy
  const t = length === 0 ? 0 : Math.max(0, Math.min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / length))
  return distance(p, { x: a.x + t * dx, y: a.y + t * dy })
}

/** `p` turned round `about` by an angle in radians, clockwise on screen. */
export function turned(p: Point, about: Point, angle: number): Point {
  if (!angle) return p
  const cos = Math.cos(angle), sin = Math.sin(angle), x = p.x - about.x, y = p.y - about.y
  return { x: about.x + x * cos - y * sin, y: about.y + x * sin + y * cos }
}

export const angleTo = (from: Point, to: Point): number => Math.atan2(to.y - from.y, to.x - from.x)
