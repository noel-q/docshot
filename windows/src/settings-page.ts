import { invoke } from '@tauri-apps/api/core'
import { listen } from '@tauri-apps/api/event'
import { type Chord, type Command, ENTRIES, type KeyProblem, Keymap, type Scope, shown } from './core/keys.ts'
import { ICONS, button, element, icon } from './dom.ts'
import { chordFrom, isHeldKey } from './key-names.ts'
import { settingsPanel } from './settings-panel.ts'
import { saveSettings, sharedSettings } from './settings.ts'

/** The window with every setting and every shortcut. Changes are saved as they are made. */
const settings = sharedSettings(() => void show())
let recording: Command | null = null
/** A shortcut that was pressed but can't just be used, and why. */
let pending: { command: Command; chord: Chord; problem: KeyProblem } | null = null
/** Wanted shortcuts that another app has. */
let taken: string[] = []

const TEXT = 'choice boxed'
interface Row { key: HTMLButtonElement; reset: HTMLButtonElement; clear: HTMLButtonElement; message: HTMLElement; answers: HTMLElement }
const rows = new Map<Command, Row>()

/** Unlike the capture screen's, these buttons can be reached with Tab. */
function reachable(b: HTMLButtonElement): HTMLButtonElement { b.tabIndex = 0; return b }

function heading(text: string, note = ''): HTMLElement {
  const title = document.createElement('h2')
  title.textContent = text
  return element('heading', title, ...(note ? [element('note', note)] : []))
}

function group(scope: Scope): HTMLElement[] {
  return ENTRIES.filter(e => e.scope === scope).map(({ command, name, usual }) => {
    const row: Row = {
      key: reachable(button(`Change the shortcut for ${name}`, '', () => record(command), `${TEXT} keys`)),
      reset: reachable(button('Back to the usual one', icon(ICONS.undo), () => ask(command, usual))),
      clear: reachable(button('No shortcut', icon(ICONS.close), () => set(command, null))),
      message: element('message'), answers: element('answers'),
    }
    row.message.setAttribute('role', 'status')
    rows.set(command, row)
    return element('shortcut', element('name', name), row.reset, row.key, row.clear, row.message, row.answers)
  })
}

// Changing one

function record(command: Command): void {
  const again = recording === command
  stop()
  if (again) return
  recording = command
  pending = null
  void invoke('pause_keys', { paused: true })
  void show()
}

function stop(): void {
  if (!recording) return
  recording = null
  void invoke('pause_keys', { paused: false })
  void show()
}

function heard(e: KeyboardEvent): void {
  if (!recording) return
  e.preventDefault(); e.stopPropagation()
  if (e.repeat || (isHeldKey(e) && !e.metaKey)) return
  const command = recording, chord = chordFrom(e)
  stop()
  // Esc backs out, except where it is the usual shortcut.
  if (shown(chord) === 'Esc' && command !== 'cardClose') return
  if (e.metaKey) { pending = { command, chord, problem: { message: 'Windows keeps shortcuts with the Windows key for itself.', blocked: true } }; void show() }
  else ask(command, chord)
}

/** Uses a shortcut if nothing stands in the way, and otherwise says what does. */
function ask(command: Command, chord: Chord): void {
  const problem = settings.keys.check(command, chord)
  if (problem) { pending = { command, chord, problem }; void show() } else set(command, chord)
}

function set(command: Command, chord: Chord | null): void {
  pending = null
  use(settings.keys.with(command, chord))
}

function use(keys: Keymap): void {
  settings.keys = keys
  saveSettings(settings)
  void show()
}

// Showing them

async function show(): Promise<void> {
  const keys = settings.keys
  const busy = new Set<string>(taken)
  if (!recording) {
    await Promise.all(ENTRIES.filter(e => e.scope === 'card').map(async ({ command }) => {
      const k = keys.get(command)
      if (k && !await invoke<boolean>('key_is_free', { key: { command, ...k } })) busy.add(command)
    }))
  }
  for (const [command, row] of rows) {
    const chord = keys.get(command), problem = pending?.command === command ? pending.problem : null
    row.key.textContent = recording === command ? 'Press the keys…' : keys.label(command) || 'None'
    row.key.setAttribute('aria-pressed', String(recording === command))
    row.reset.style.visibility = keys.isUsual(command) ? 'hidden' : ''
    row.clear.style.visibility = chord ? '' : 'hidden'
    row.message.textContent = problem?.message
      ?? (!recording && chord && busy.has(command) ? `Another app is using ${shown(chord)}, so it won’t work here until that app lets go of it.` : '')
    row.answers.replaceChildren()
    if (pending && problem && !problem.blocked) {
      const { chord: wanted } = pending
      row.answers.append(
        reachable(button('', problem.other ? 'Use it here instead' : 'Use it anyway', () => set(command, wanted), TEXT)),
        reachable(button('', 'Leave it as it was', () => { pending = null; void show() }, TEXT)))
    }
  }
}

const all = reachable(button('Every shortcut back to the usual one', 'Reset every shortcut', () => {
  if (!confirm('Put every shortcut back to the usual one?')) return
  pending = null
  use(Keymap.usual)
}, TEXT))

const general = settingsPanel(settings, () => saveSettings(settings))
for (const input of general.querySelectorAll('input')) input.tabIndex = 0
document.body.classList.add('settings')
document.body.append(element('page',
  heading('General'), general,
  heading('Take a screenshot', 'These work in any app.'), ...group('anywhere'),
  heading('On the capture screen', 'Esc goes back a step and the arrow keys nudge, whatever you choose here.'), ...group('capture'),
  heading('After a screenshot', 'These work while the pointer is on the card. You can use a key by itself, such as C. As other apps need those for typing, they only work for a few seconds after you move the pointer over the card. The keys on the card are lit while they work.'), ...group('card'),
  all))

addEventListener('keydown', heard, true)
// Windows only says when Print Screen is let go.
addEventListener('keyup', e => { if (e.key === 'PrintScreen') heard(e) }, true)
addEventListener('blur', stop)
addEventListener('contextmenu', e => e.preventDefault())
const refresh = async (): Promise<void> => { taken = await invoke<string[]>('keys_taken'); await show() }
void listen('keys-taken', () => void refresh())
void refresh()
