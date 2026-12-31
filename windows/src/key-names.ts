import { type Chord, chordOf } from './core/keys.ts'

/** What each key types without Shift, on this keyboard. Filled in once the browser has said. */
let layout = new Map<string, string>()
const keyboard = (navigator as { keyboard?: { getLayoutMap(): Promise<Map<string, string>> } }).keyboard
void keyboard?.getLayoutMap().then(m => { layout = new Map(m) }, () => {})

const HELD = ['Control', 'Shift', 'Alt', 'AltGraph', 'Meta']
/** Shift, Ctrl and the like, which are only ever part of a shortcut. */
export const isHeldKey = (e: KeyboardEvent): boolean => HELD.includes(e.key)

/** Names a key by what it types without Shift, whatever the keyboard layout. */
export function keyName(e: KeyboardEvent): string {
  if (e.key.length !== 1) return e.key
  // Some keyboards have > on a key of its own, above <. Everywhere else it is above the full stop.
  if (e.shiftKey && (e.key === '>' || e.key === '<')) return e.key === '>' ? '.' : ','
  if (!e.shiftKey && !e.altKey) return e.key.toLowerCase()
  const digit = /^Digit(\d)$/.exec(e.code)?.[1], letter = /^Key([A-Z])$/.exec(e.code)?.[1]
  return (layout.get(e.code) ?? digit ?? letter ?? e.key).toLowerCase()
}

export const chordFrom = (e: KeyboardEvent): Chord => chordOf(keyName(e), { ctrl: e.ctrlKey, shift: e.shiftKey, alt: e.altKey })
