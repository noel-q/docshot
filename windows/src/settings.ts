import { Keymap } from './core/keys.ts'
import { DEFAULT_STYLE, type Style, readStyle } from './core/style.ts'

export const THEMES = ['system', 'light', 'dark'] as const
/** `system` does what Windows does. */
export type ThemeChoice = (typeof THEMES)[number]

export interface Settings {
  /** Finishing a capture copies it. Turned off, the Copy button does it. */
  copyAutomatically: boolean
  keepRegion: boolean
  /** How long the card shows once the picture is copied, saved or pinned. */
  cardSeconds: number
  cardStays: boolean
  /** The card has the keyboard after a capture, so its shortcuts work without pointing at it. */
  cardTakesKeyboard: boolean
  theme: ThemeChoice
  /** The colour of whatever is chosen or pointed at. Null is DocShot's own. */
  accent: string | null
  keys: Keymap
  style: Style
}

export const CARD_SECONDS = [2, 60] as const

const KEY = 'docshot.settings'

export function readSettings(text: string | null): Settings {
  let saved: Record<string, unknown> = {}
  try { saved = (text && JSON.parse(text)) || {} } catch { /* Damaged settings are the same as none. */ }
  const flag = (key: string, fallback: boolean): boolean => typeof saved[key] === 'boolean' ? saved[key] : fallback
  const seconds = saved.cardSeconds
  return {
    copyAutomatically: flag('copyAutomatically', true),
    keepRegion: flag('keepRegion', false),
    cardSeconds: typeof seconds === 'number' && seconds >= CARD_SECONDS[0] && seconds <= CARD_SECONDS[1] ? seconds : 8,
    cardStays: flag('cardStays', false),
    cardTakesKeyboard: flag('cardTakesKeyboard', false),
    theme: THEMES.find(t => t === saved.theme) ?? 'system',
    accent: typeof saved.accent === 'string' && /^#[0-9a-f]{6}$/.test(saved.accent) ? saved.accent : null,
    keys: Keymap.read(saved.keys),
    style: saved.style ? readStyle(saved.style) : DEFAULT_STYLE,
  }
}

let shared: Settings | null = null
/** The one copy on this page. `changed` is called when another of DocShot's windows changes them. */
export function sharedSettings(changed?: () => void): Settings {
  const settings = shared ??= readSettings(localStorage.getItem(KEY))
  addEventListener('storage', e => {
    if (e.key !== KEY) return
    Object.assign(settings, readSettings(e.newValue))
    changed?.()
  })
  return settings
}
export const saveSettings = (s: Settings): void => localStorage.setItem(KEY, JSON.stringify(s))
