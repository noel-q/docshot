export const COMMANDS = [
  ['takeRegion', 'anywhere', 'Choose a region', 'PrtScn'],
  ['takeAndDraw', 'anywhere', 'Choose a region and draw on it', 'Shift+PrtScn'],
  ['takeMonitor', 'anywhere', 'Copy the whole monitor', 'Ctrl+PrtScn'],
  ['takeRegionToo', 'anywhere', 'Choose a region, second shortcut', 'Ctrl+Shift+Alt+S'],

  ['region', 'capture', 'Region', 'Tab'],
  ['select', 'capture', 'Select', 'V'],
  ['rectangle', 'capture', 'Rectangle', 'R'],
  ['ellipse', 'capture', 'Ellipse', 'O'],
  ['arrow', 'capture', 'Arrow', 'A'],
  ['line', 'capture', 'Line', 'L'],
  ['pen', 'capture', 'Pen', 'F'],
  ['text', 'capture', 'Text', 'T'],
  ['step', 'capture', 'Step number', 'N'],
  ['highlight', 'capture', 'Highlight', 'H'],
  ['redact', 'capture', 'Redact', 'X'],
  ['blur', 'capture', 'Blur', 'B'],
  ['pixelate', 'capture', 'Pixelate', 'P'],
  ['eyedropper', 'capture', 'Pick a colour from the screen', 'I'],
  ['copy', 'capture', 'Finish and copy', 'Ctrl+C'],
  ['save', 'capture', 'Finish and save', 'Ctrl+S'],
  ['pin', 'capture', 'Finish and pin', 'Ctrl+P'],
  ['finish', 'capture', 'Finish', 'Enter'],
  ['wholeDesktop', 'capture', 'Take every monitor', 'Space'],
  ['wholeMonitor', 'capture', 'Take this monitor', '`'],
  ['undo', 'capture', 'Undo', 'Ctrl+Z'],
  ['redo', 'capture', 'Redo', 'Ctrl+Y'],
  ['bringBack', 'capture', 'Bring back the last drawings', 'G'],
  ['delete', 'capture', 'Delete', 'Del'],
  ['bigger', 'capture', 'Thicker or stronger', ']'],
  ['smaller', 'capture', 'Thinner or weaker', '['],
  ['textBigger', 'capture', 'Bigger text', 'Ctrl+.'],
  ['textSmaller', 'capture', 'Smaller text', 'Ctrl+,'],

  ['cardCopy', 'card', 'Copy', 'Ctrl+C'],
  ['cardEdit', 'card', 'Edit', 'Ctrl+E'],
  ['cardPin', 'card', 'Pin', 'Ctrl+P'],
  ['cardSave', 'card', 'Save', 'Ctrl+S'],
  ['cardAgain', 'card', 'Recapture', 'Ctrl+R'],
  ['cardClose', 'card', 'Close', 'Esc'],
] as const

/** Everything a shortcut can be set for, in the order that settings lists them. */
export type Command = (typeof COMMANDS)[number][0]
/** Where a shortcut works: in any app, on the capture screen, or with the pointer on a card. */
export type Scope = 'anywhere' | 'capture' | 'card'
export interface Entry { command: Command; scope: Scope; name: string; usual: Chord }

/** A key with what is held down. Keys go by what they type without Shift, or by name, such as Escape and F5. */
export interface Chord { ctrl: boolean; shift: boolean; alt: boolean; key: string }

const SHOWN: Record<string, string> = {
  Escape: 'Esc', Delete: 'Del', PrintScreen: 'PrtScn', ' ': 'Space', ArrowLeft: 'Left', ArrowRight: 'Right', ArrowUp: 'Up', ArrowDown: 'Down',
  PageUp: 'Page Up', PageDown: 'Page Down', ScrollLock: 'Scroll Lock',
}
/** The other keys with names that DocShot can use. */
const NAMED = ['Enter', 'Tab', 'Backspace', 'Insert', 'Home', 'End', 'Pause']

export const chordOf = (key: string, mods: { ctrl?: boolean; shift?: boolean; alt?: boolean } = {}): Chord =>
  ({ ctrl: !!mods.ctrl, shift: !!mods.shift, alt: !!mods.alt, key: key.length === 1 ? key.toLowerCase() : key })

const isFunctionKey = (c: Chord): boolean => /^F([1-9]|1\d|2[0-4])$/.test(c.key)
export const isArrow = (c: Chord): boolean => c.key.startsWith('Arrow')
const isKnown = (c: Chord): boolean => c.key.length === 1 ? c.key >= ' ' && c.key !== '\x7f' : isFunctionKey(c) || NAMED.includes(c.key) || c.key in SHOWN

/** Whether someone presses this in the middle of ordinary typing. */
export const types = (c: Chord): boolean =>
  !c.ctrl && !c.alt && !isFunctionKey(c) && !['Escape', 'PrintScreen', 'Pause', 'ScrollLock', 'Insert'].includes(c.key)

export const shown = (c: Chord): string =>
  `${c.ctrl ? 'Ctrl+' : ''}${c.shift ? 'Shift+' : ''}${c.alt ? 'Alt+' : ''}${SHOWN[c.key] ?? (c.key.length === 1 ? c.key.toUpperCase() : c.key)}`

/** Reads what `shown` writes. Null when it isn't a shortcut. */
export function parseChord(text: string): Chord | null {
  const take = (held: string): boolean => {
    if (!text.toLowerCase().startsWith(held) || text.length === held.length) return false
    text = text.slice(held.length)
    return true
  }
  const ctrl = take('ctrl+'), shift = take('shift+'), alt = take('alt+')
  const name = Object.keys(SHOWN).find(k => SHOWN[k]!.toLowerCase() === text.toLowerCase())
  const chord = chordOf(name ?? text, { ctrl, shift, alt })
  return isKnown(chord) ? chord : null
}

const same = (a: Chord | null, b: Chord | null): boolean => (a && shown(a)) === (b && shown(b))

export const ENTRIES: readonly Entry[] = COMMANDS.map(([command, scope, name, usual]) => ({ command, scope, name, usual: parseChord(usual)! }))
const ABOUT = new Map(ENTRIES.map(e => [e.command, e]))
export const about = (c: Command): Entry => ABOUT.get(c)!

/** Second keys for the same thing. They give way to anything they are set for. */
const SPARE: readonly [Chord, Command][] = [
  [chordOf('e'), 'ellipse'], [chordOf('z', { ctrl: true, shift: true }), 'redo'], [chordOf('Backspace'), 'delete'],
]

/** Windows keeps these for itself, or people rely on them too much to lose them. */
const WINDOWS = ['Alt+Tab', 'Shift+Alt+Tab', 'Alt+F4', 'Alt+Esc', 'Alt+Space', 'Ctrl+Esc', 'Ctrl+Shift+Esc', 'Ctrl+Alt+Del', 'Alt+Enter']

/**
 * The capture screen covers the cards, so those two can share keys. A shortcut that works anywhere is taken before either
 * of them would see it.
 */
const meet = (a: Scope, b: Scope): boolean => a === b || a === 'anywhere' || b === 'anywhere'

/** Why a shortcut can't be used, or shouldn't be without a second thought. */
export interface KeyProblem {
  message: string
  /** It can't be used at all. Otherwise it is up to whoever is setting it. */
  blocked: boolean
  /** What already has it, and would lose it. */
  other?: Command
}

/** Which keys do what. A changed one is a new map, so nothing sees it half changed. */
export class Keymap {
  static readonly usual = new Keymap(new Map(ENTRIES.map(e => [e.command, e.usual])))
  private readonly chords: ReadonlyMap<Command, Chord | null>
  private constructor(chords: ReadonlyMap<Command, Chord | null>) { this.chords = chords }

  get(c: Command): Chord | null { return this.chords.get(c) ?? null }
  /** The shortcut as people read it, or nothing when there isn't one. */
  label(c: Command): string { const k = this.get(c); return k ? shown(k) : '' }
  /** The name of a button with its shortcut, for its tooltip. */
  titled(name: string, c: Command): string { const k = this.label(c); return k ? `${name} (${k})` : name }
  isUsual(c: Command): boolean { return same(this.get(c), about(c).usual) }

  /** What a press does in one place. */
  find(scope: Scope, chord: Chord): Command | null {
    const exactly = (k: Chord): Command | null =>
      ENTRIES.find(e => e.scope === scope && same(this.get(e.command), k))?.command
      ?? SPARE.find(([spare, c]) => same(spare, k) && about(c).scope === scope && this.get(c))?.[1] ?? null
    // Shift changes nothing unless a shortcut asks for it, so Caps Lock habits and Ctrl+Shift+> still work.
    return exactly(chord) ?? (chord.shift ? exactly({ ...chord, shift: false }) : null)
  }

  /** What stands in the way of using a shortcut. Null when nothing does. */
  check(command: Command, chord: Chord): KeyProblem | null {
    const { scope } = about(command), text = shown(chord), bare = !chord.ctrl && !chord.alt
    const no = (message: string): KeyProblem => ({ message, blocked: true })
    if (!isKnown(chord)) return no('DocShot can’t use that key.')
    if (WINDOWS.includes(text)) return no(`Windows uses ${text} itself.`)
    if (scope === 'capture') {
      if (chord.key === 'Escape') return no('Esc always goes back a step on the capture screen.')
      if (isArrow(chord) && bare) return no('The arrow keys always nudge what is selected.')
    } else if (text === 'F12') return no('Windows keeps F12 for itself.')
    if (scope === 'anywhere' && (types(chord) || chord.key === 'Escape')) return no(`${text} would stop working in every other app. Add Ctrl or Alt to it.`)
    const other = ENTRIES.find(e => e.command !== command && same(this.get(e.command), chord) && meet(e.scope, scope))
    if (other) {
      const where = other.scope === scope ? '' : { anywhere: ', which works everywhere', capture: ' on the capture screen', card: ' on the card' }[other.scope]
      return { message: `${text} is already used for “${other.name}”${where}.`, blocked: false, other: other.command }
    }
    const unusual = isFunctionKey(chord) ? !bare : (chord.ctrl && chord.alt) || (chord.shift && !bare)
    if (scope === 'anywhere' && !['PrintScreen', 'Pause', 'ScrollLock'].includes(chord.key) && !unusual) {
      return { message: `${text} would stop working in every other app while DocShot is running.`, blocked: false }
    }
    return null
  }

  /** The map with one shortcut changed. Whatever had it goes without, unless it is asked for something not allowed. */
  with(command: Command, chord: Chord | null): Keymap {
    if (chord && this.check(command, chord)?.blocked) return this
    const next = new Map(this.chords)
    if (chord) for (const e of ENTRIES) if (e.command !== command && same(this.get(e.command), chord) && meet(e.scope, about(command).scope)) next.set(e.command, null)
    next.set(command, chord)
    return new Keymap(next)
  }

  /** Only what was changed is saved, so better defaults later still reach everyone else. */
  toJSON(): Record<string, string> {
    return Object.fromEntries(ENTRIES.filter(e => !this.isUsual(e.command)).map(e => [e.command, this.label(e.command)]))
  }

  /** Anything damaged or not allowed keeps its default. A key saved for two things goes to the first that has it. */
  static read(saved: unknown): Keymap {
    if (typeof saved !== 'object' || saved === null) return Keymap.usual
    const changed = new Map<Command, Chord | null>()
    for (const { command } of ENTRIES) {
      const text = (saved as Record<string, unknown>)[command]
      if (typeof text !== 'string') continue
      const chord = parseChord(text)
      if (text === '') changed.set(command, null)
      else if (chord && !Keymap.usual.check(command, chord)?.blocked) changed.set(command, chord)
    }
    // Cleared first, or two that swapped keys would take them off each other.
    let map = new Keymap(new Map(ENTRIES.map(e => [e.command, changed.has(e.command) ? null : e.usual])))
    for (const [command, chord] of changed) {
      const taken = [...changed.keys()].some(c => c !== command && chord && same(map.get(c), chord) && meet(about(c).scope, about(command).scope))
      if (chord && !taken) map = map.with(command, chord)
    }
    return map
  }
}
