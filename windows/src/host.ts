import type { Point, Rect } from './core/geometry.ts'
import type { Action } from './core/session.ts'
import type { Picture } from './render.ts'

/** The frozen desktop and what was on it. All coordinates start at the picture's top left. */
export interface Frame {
  picture: Picture
  monitors: Rect[]
  windows: Rect[]
  pointer: Point
  keepRegion: boolean
}

/** What the capture screen needs from the app round it. */
export interface Host {
  onCapture(start: (frame: Frame) => void): void
  finish(action: Action, picture: OffscreenCanvas): Promise<void>
  cancel(): void
}
