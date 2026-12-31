import type { Point, Rect } from './core/geometry.ts'
import type { Keymap } from './core/keys.ts'
import type { CardAction } from './preview-card.ts'
import type { Picture } from './render.ts'

/** The frozen desktop and what was on it. All coordinates start at the picture's top left. */
export interface Frame {
  picture: Picture
  monitors: Rect[]
  windows: Rect[]
  pointer: Point
}

/** `region` picks and finishes, `edit` keeps the region open, and `monitor` takes the one under the pointer at once. */
export type Mode = 'region' | 'edit' | 'monitor'

/** The cards in the corner, wherever they are shown. */
export interface Cards {
  add(id: string, image: OffscreenCanvas): Promise<void>
  /** `safe` says the picture has been copied, saved or pinned, so the card may go by itself. */
  say(id: string, text: string, safe: boolean): void
  hide(id: string): void
  show(id: string): void
  remove(id: string): void
  /** Gives the newest card the keyboard, until someone goes elsewhere or the last card has gone. */
  focus(): void
  onAction(act: (id: string, action: CardAction) => void): void
}

/** What DocShot needs from the system round it: a browser for the demo, or the desktop app. */
export interface Host {
  readonly cards: Cards
  onShortcut(press: (mode: Mode) => void): void
  /** Whether an earlier version was told to leave PrtScn alone, before every shortcut could be changed. */
  leftPrintScreen?(): Promise<boolean>
  /** Answers to these keys from now on, whatever app is in front. */
  useKeys(keys: Keymap): void
  capture(): Promise<Frame>
  /** Puts the capture screen in front, once it has been drawn. */
  reveal(): Promise<void>
  /** With `cardNext` the keyboard is about to go to a card, so it isn't given back to the app in use in between. */
  conceal(cardNext: boolean): Promise<void>
  /** Takes the keyboard back from a card that Windows gave it to. */
  giveBackKeyboard(): Promise<void>
  copy(image: OffscreenCanvas): Promise<void>
  /** False when the person backs out of choosing a file. */
  save(image: OffscreenCanvas, name: string): Promise<boolean>
  /** `at` is where the picture was on the desktop. */
  pin(image: OffscreenCanvas, at: Point): Promise<void>
}
