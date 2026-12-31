import { type Command, types } from './core/keys.ts'
import { ICONS, button, element, icon } from './dom.ts'
import type { Settings } from './settings.ts'

export type CardAction = 'copy' | 'save' | 'edit' | 'pin' | 'again' | 'close' | 'settings'

/** How many of a card's keys DocShot holds. Those people type with are held for as short a time as possible. */
export type HeldKeys = 'none' | 'notTyped' | 'all'

const BUTTONS: [CardAction, string, string, Command][] = [
  ['copy', 'Copy', 'Copy to the clipboard', 'cardCopy'], ['edit', 'Edit', 'Change the drawings', 'cardEdit'],
  ['pin', 'Pin', 'Keep on top of other windows', 'cardPin'],
  ['save', 'Save', 'Save as a file', 'cardSave'], ['again', 'Recapture', 'Choose the region again and keep your drawings', 'cardAgain'],
]

/** What shows in the corner after a capture. It leaves by itself only once the picture is safe somewhere. */
export class PreviewCard {
  readonly element: HTMLElement
  private readonly status = element('status')
  private timer: ReturnType<typeof setTimeout> | undefined
  private safe = false
  private readonly press: (action: CardAction, from: HTMLElement) => void
  private readonly settings: Settings
  private readonly held: () => boolean
  private readonly labels: ((held: HeldKeys) => void)[] = []

  /** `held` keeps the card up, such as while its settings are open. */
  constructor(image: HTMLElement, settings: Settings, held: () => boolean, press: (action: CardAction, from: HTMLElement) => void) {
    this.settings = settings
    this.held = held
    image.classList.add('shot')
    this.press = press
    const buttons = element('buttons', ...BUTTONS.map(([action, name, title, command]) => {
      const key = document.createElement('kbd')
      const b = button(title, `${icon(ICONS[action as keyof typeof ICONS])}<span>${name}</span>`, at => press(action, at))
      b.append(key)
      this.labels.push(held => {
        const chord = settings.keys.get(command)
        key.textContent = settings.keys.label(command)
        b.title = settings.keys.titled(title, command)
        // Lit while pressing it would work, as a key without Ctrl only does for a moment.
        key.classList.toggle('lit', !!chord && (held === 'all' || (held === 'notTyped' && !types(chord))))
      })
      return b
    }))
    const close = button('Close', icon(ICONS.close), b => press('close', b))
    this.labels.push(() => { close.title = settings.keys.titled('Close', 'cardClose') })
    this.element = element('card', image, element('line', this.status, button('Settings', icon(ICONS.settings), b => press('settings', b)), close), buttons)
    this.element.setAttribute('role', 'group')
    this.element.setAttribute('aria-label', 'Screenshot')
    this.status.setAttribute('role', 'status')
    this.element.addEventListener('pointerenter', () => clearTimeout(this.timer))
    this.element.addEventListener('pointerleave', () => this.wait())
  }

  /** `safe` says the picture has been copied, saved or pinned, so the card may go. */
  say(text: string, safe: boolean): void {
    this.status.textContent = text
    this.safe ||= safe
    if (!this.element.matches(':hover')) this.wait()
  }

  /** Shows the shortcuts, and which of them would work now. */
  relabel(held: HeldKeys): void { for (const show of this.labels) show(held) }

  hide(): void { clearTimeout(this.timer); this.element.hidden = true }
  show(): void { this.element.hidden = false; this.wait() }
  remove(): void { clearTimeout(this.timer); this.element.remove() }

  /** Starts the time again, for when the settings change too. */
  wait(): void {
    clearTimeout(this.timer)
    if (!this.safe || this.element.hidden || this.settings.cardStays) return
    // Time spent behind a capture doesn't count: nobody could see the card then.
    this.timer = setTimeout(() => {
      if (this.element.checkVisibility() && !this.held() && !this.element.matches(':hover')) this.press('close', this.element)
      else this.wait()
    }, this.settings.cardSeconds * 1000)
  }
}
