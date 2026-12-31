import { invoke } from '@tauri-apps/api/core'
import { emitTo, listen } from '@tauri-apps/api/event'
import type { Point, Rect } from './core/geometry.ts'
import { type Chord, ENTRIES, type Keymap, type Scope } from './core/keys.ts'
import type { Host, Mode } from './host.ts'
import type { CardAction } from './preview-card.ts'

interface Shot { mode: Mode; width: number; height: number; monitors: Rect[]; windows: Rect[]; pointer: Point }

/** Sent to the cards' own window. */
export type CardMessage =
  | { do: 'add'; id: string; width: number; height: number }
  | { do: 'say'; id: string; text: string; safe: boolean }
  | { do: 'hide' | 'show' | 'remove'; id: string }
  | { do: 'focus' }

const CARD_WIDTH = 306, CARD_HEIGHT = 180

/** Sends a picture as plain pixels. Windows gets them much sooner than if the page made a PNG first. */
function send<T>(command: string, image: OffscreenCanvas, details: Record<string, string | number> = {}): Promise<T> {
  const { data, width, height } = image.getContext('2d')!.getImageData(0, 0, image.width, image.height)
  const headers = Object.fromEntries(Object.entries({ width, height, ...details }).map(([k, v]) => [k, String(v)]))
  return invoke<T>(command, new Uint8Array(data.buffer), { headers })
}

/** Asks Windows for the keys of one place, all of them or those that `wanted` picks. */
export function holdKeys(scope: Scope, keys: Keymap, wanted: (c: Chord) => boolean = () => true): Promise<void> {
  const list = ENTRIES.filter(e => e.scope === scope).flatMap(({ command }) => { const k = keys.get(command); return k && wanted(k) ? [{ command, ...k }] : [] })
  return invoke('hold_keys', { group: scope, keys: list })
}

const drawn = (): Promise<void> => new Promise(r => requestAnimationFrame(() => requestAnimationFrame(() => r())))

/** The desktop app. Cards and pins live in windows of their own, and are told what to show by message. */
export function tauriHost(): Host {
  let shot: Shot | null = null, keys: Keymap | null = null
  /** The tray names the first shortcut for a region that no other app has. */
  const nameInTray = async (): Promise<void> => {
    const taken = await invoke<string[]>('keys_taken')
    const command = (['takeRegion', 'takeRegionToo'] as const).find(c => keys?.get(c) && !taken.includes(c))
    await invoke('tray_shortcut', { shortcut: command ? keys!.label(command) : '' })
  }
  void listen('keys-taken', () => void nameInTray())
  const tell = (message: CardMessage): Promise<void> => emitTo('cards', 'card', message)
  return {
    cards: {
      async add(id, image) {
        // A small copy is enough, at the screen's own sharpness.
        const fit = Math.min(CARD_WIDTH * devicePixelRatio / image.width, CARD_HEIGHT * devicePixelRatio / image.height, 1)
        const small = new OffscreenCanvas(Math.max(1, Math.round(image.width * fit)), Math.max(1, Math.round(image.height * fit)))
        const g = small.getContext('2d')!
        g.imageSmoothingQuality = 'high'
        g.drawImage(image, 0, 0, small.width, small.height)
        await send('card_image', small, { id })
        await tell({ do: 'add', id, width: small.width / devicePixelRatio, height: small.height / devicePixelRatio })
      },
      say: (id, text, safe) => void tell({ do: 'say', id, text, safe }),
      hide: id => void tell({ do: 'hide', id }),
      show: id => void tell({ do: 'show', id }),
      remove: id => { void tell({ do: 'remove', id }); void invoke('card_gone', { id }) },
      focus: () => void tell({ do: 'focus' }),
      onAction: act => void listen<{ id: string; action: CardAction }>('card-action', e => act(e.payload.id, e.payload.action)),
    },
    onShortcut: press => void listen<Shot>('shortcut', e => { shot = e.payload; press(shot.mode) }),
    async leftPrintScreen() { return invoke<boolean>('left_print_screen') },
    useKeys(now) { keys = now; void holdKeys('anywhere', now).then(nameInTray) },
    async capture() {
      const { width, height, monitors, windows, pointer } = shot!
      const pixels = new Uint8ClampedArray(await invoke<ArrayBuffer>('frame_pixels'))
      const picture = new OffscreenCanvas(width, height)
      picture.getContext('2d')!.putImageData(new ImageData(pixels, width, height), 0, 0)
      return { picture, monitors, windows, pointer }
    },
    async reveal() { await drawn(); await invoke('reveal') },
    conceal: cardNext => invoke('conceal', { cardNext }),
    giveBackKeyboard: () => invoke('give_back_keyboard'),
    copy: image => send('copy', image),
    save: (image, name) => send('save', image, { name }),
    pin: (image, at) => send('pin', image, { x: at.x, y: at.y }),
  }
}
