import type { Point, Rect } from './core/geometry.ts'
import type { Picture } from './render.ts'

/** The frozen desktop and what was on it. All coordinates start at the picture's top left. */
export interface Frame {
  picture: Picture
  monitors: Rect[]
  windows: Rect[]
  pointer: Point
}

/** What DocShot needs from the system round it: a browser for the demo, the desktop app later. */
export interface Host {
  onShortcut(press: () => void): void
  capture(): Promise<Frame>
  copy(png: Blob): Promise<void>
  /** False when the person backs out of choosing a file. */
  save(png: Blob, name: string): Promise<boolean>
}
