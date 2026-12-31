import { invoke } from '@tauri-apps/api/core'
import { emitTo, listen } from '@tauri-apps/api/event'
import { CardStack, cardAction } from './card-stack.ts'
import { $ } from './dom.ts'
import { type Command, types } from './core/keys.ts'
import type { HeldKeys } from './preview-card.ts'
import { sharedSettings } from './settings.ts'
import { applyTheme } from './theme.ts'
import { type CardMessage, holdKeys } from './tauri-host.ts'

/** The window in the corner that holds the cards. It is only ever as big as they are. */
const stack = new CardStack((id, action) => void emitTo('overlay', 'card-action', { id, action }), () => void fit())
const cards = $('cards'), MARGIN = 16

stack.openAll = () => void invoke('open_settings')
const settings = sharedSettings(() => { hold(held); applyTheme(settings) })
applyTheme(settings)
let over = false, held: HeldKeys = 'none', still: ReturnType<typeof setTimeout> | undefined
/** How long a key that people type with works for, once the pointer stops moving. */
const TYPED_KEYS_MS = 4000

/** The card's keys work only while the pointer is on it, so the app in use keeps its own. */
function hover(now: boolean): void {
  if (now === over) return
  over = now
  clearTimeout(still)
  hold(now ? 'notTyped' : 'none')
}
function hold(now: HeldKeys): void {
  held = now
  void holdKeys('card', settings.keys, c => now === 'all' || (now === 'notTyped' && !types(c)))
}
cards.addEventListener('pointerenter', () => hover(true))
cards.addEventListener('pointerleave', () => hover(false))
// A key without Ctrl or Alt is one people type with, and the app in use still has the keyboard. So it is only taken for a few
// seconds after the pointer moves over a card, and never because a card appeared under a pointer at rest.
let last = ''
addEventListener('pointermove', e => {
  const at = `${e.screenX} ${e.screenY}`, moved = last !== '' && at !== last
  last = at
  if (!over || !moved) return
  clearTimeout(still)
  still = setTimeout(() => { if (over) hold('notTyped') }, TYPED_KEYS_MS)
  if (held !== 'all') hold('all')
})

function fit(): Promise<void> {
  const r = $('cards').getBoundingClientRect(), scale = devicePixelRatio
  const empty = r.height === 0
  // A window that goes from under the pointer never says the pointer left.
  if (empty) hover(false)
  return invoke('cards_fit', { width: Math.ceil((r.width + MARGIN * 2) * scale), height: empty ? 0 : Math.ceil((r.height + MARGIN * 2) * scale) })
}

void listen<CardMessage>('card', ({ payload: m }) => {
  if (m.do === 'add') {
    const image = new Image()
    image.src = `http://docshot.localhost/${m.id}`
    image.alt = ''; image.draggable = false
    image.style.width = `${m.width}px`; image.style.height = `${m.height}px`
    stack.add(m.id, image)
  } else if (m.do === 'say') stack.say(m.id, m.text, m.safe)
  // The window has to be there before it can have the keyboard.
  else if (m.do === 'focus') void fit().then(() => invoke('cards_focus'))
  else stack[m.do](m.id)
})
void listen<Command>('card-key', e => stack.key(cardAction(e.payload)))
// Time behind the capture screen doesn't count towards a card's time.
void listen<boolean>('capturing', e => {
  document.body.classList.toggle('capturing', e.payload)
  // The capture screen needs Esc and Ctrl+C for itself.
  if (e.payload) hover(false)
  // A card that was under the pointer when the capture opened never heard it leave.
  else stack.restart()
})
// Only when it was given the keyboard. Otherwise its keys arrive one by one, through Windows.
addEventListener('keydown', e => stack.keydown(e))
addEventListener('contextmenu', e => e.preventDefault())
